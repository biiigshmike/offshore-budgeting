import Foundation

nonisolated enum YNABRegisterImportParser {
    enum DateOrder: CaseIterable, Hashable, Sendable {
        case monthDayYear
        case dayMonthYear
    }

    enum ParseError: LocalizedError, Equatable {
        case planExport
        case missingRegisterColumns
        case duplicateRegisterColumn
        case noUsableTransactions
        case ambiguousDateOrder

        var errorDescription: String? {
            switch self {
            case .planExport:
                String(localized: "This is a YNAB plan file. Choose the transaction register from the export.")
            case .missingRegisterColumns:
                String(localized: "Choose a YNAB register CSV or TSV with Account, Date, Payee, Outflow, and Inflow columns.")
            case .duplicateRegisterColumn:
                String(localized: "This file has duplicate register columns. Download a fresh YNAB register.")
            case .noUsableTransactions:
                String(localized: "There are no usable transactions in this YNAB register.")
            case .ambiguousDateOrder:
                String(localized: "Choose the date format used in your YNAB register.")
            }
        }
    }

    static func parse(url: URL, dateOrder: DateOrder? = nil) throws -> [HistoryImportRow] {
        try parse(contents: CSVParser.readContents(url: url), dateOrder: dateOrder)
    }

    static func parse(contents: String, dateOrder: DateOrder? = nil) throws -> [HistoryImportRow] {
        try parse(export: YNABDelimitedExport(contents: contents), dateOrder: dateOrder)
    }

    static func parse(export: YNABDelimitedExport, dateOrder: DateOrder? = nil) throws -> [HistoryImportRow] {
        let csv = export.csv
        let columns = try Columns(headers: export.headers)
        let dates = try resolveDates(
            csv.rows.enumerated().map { index, fields in
                csv.malformedRowIndices.contains(index) ? "" : columns.value(.date, in: fields)
            },
            dateOrder: dateOrder
        )

        let transactions = csv.rows.enumerated().map { index, fields in
            RegisterRow(
                id: index + 2,
                fields: fields,
                columns: columns,
                date: dates[index],
                amounts: export.amounts,
                isMalformed: csv.malformedRowIndices.contains(index)
            )
        }
        let rows = applyingSplitDispositions(to: transactions)
        guard rows.contains(where: { $0.disposition != .invalid }) else { throw ParseError.noUsableTransactions }
        return rows
    }

    static func resolveDates(_ values: [String], dateOrder: DateOrder?) throws -> [Date?] {
        let calendar = Calendar(identifier: .gregorian)
        let dates = values.map { DateCandidates($0, calendar: calendar) }
        let order = try dateOrder ?? inferredDateOrder(from: dates)
        return dates.map { $0.date(for: order) }
    }

    static func inferDateOrder(for values: [String]) throws -> DateOrder {
        try inferredDateOrder(from: values.map { DateCandidates($0) })
    }

    private static func inferredDateOrder(from dates: [DateCandidates]) throws -> DateOrder {
        let evidence = Set(dates.compactMap(\.unambiguousOrder))
        if evidence.count == 1, let order = evidence.first { return order }
        if evidence.count > 1 || dates.contains(where: \.needsDateOrder) {
            throw ParseError.ambiguousDateOrder
        }
        return .monthDayYear
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private enum Field: String {
        case account, date, payee, outflow, inflow, category, memo
        case categoryPath = "category group/category"
        case categoryGroup = "category group"
        case clearingStatus = "cleared"
    }

    private struct Columns {
        let indexes: [Field: Int]

        init(headers: [String]) throws {
            if headers.contains("month"), !headers.contains("outflow") {
                throw ParseError.planExport
            }

            var indexes: [Field: Int] = [:]
            for (index, header) in headers.enumerated() {
                guard let field = Field(rawValue: header) else { continue }
                guard indexes.updateValue(index, forKey: field) == nil else {
                    throw ParseError.duplicateRegisterColumn
                }
            }
            let required: [Field] = [.account, .date, .payee, .outflow, .inflow]
            guard required.allSatisfy({ indexes[$0] != nil }) else {
                throw ParseError.missingRegisterColumns
            }
            self.indexes = indexes
        }

        func value(_ field: Field, in fields: [String]) -> String {
            guard let index = indexes[field], fields.indices.contains(index) else { return "" }
            return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private struct DateCandidates {
        let monthFirst: Date?
        let dayFirst: Date?

        init(_ text: String = "", calendar: Calendar = Calendar(identifier: .gregorian)) {
            guard let separator = text.first(where: { "/-.".contains($0) }) else {
                monthFirst = nil
                dayFirst = nil
                return
            }
            let parts = text.split(separator: separator, omittingEmptySubsequences: false)
            guard parts.count == 3,
                  let first = Int(parts[0]), let middle = Int(parts[1]), let last = Int(parts[2]) else {
                monthFirst = nil
                dayFirst = nil
                return
            }

            func makeDate(year: Int, month: Int, day: Int) -> Date? {
                guard (1000...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
                      let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
                    return nil
                }
                let components = calendar.dateComponents([.month, .day], from: date)
                return components.month == month && components.day == day ? date : nil
            }

            if parts[0].count == 4, parts[1].count <= 2, parts[2].count <= 2 {
                let date = makeDate(year: first, month: middle, day: last)
                monthFirst = date
                dayFirst = date
            } else if parts[0].count <= 2, parts[1].count <= 2, [2, 4].contains(parts[2].count) {
                let year = parts[2].count == 4 ? last : (last < 70 ? 2000 : 1900) + last
                monthFirst = makeDate(year: year, month: first, day: middle)
                dayFirst = makeDate(year: year, month: middle, day: first)
            } else {
                monthFirst = nil
                dayFirst = nil
            }
        }

        var unambiguousOrder: DateOrder? {
            if monthFirst != nil && dayFirst == nil { return .monthDayYear }
            if dayFirst != nil && monthFirst == nil { return .dayMonthYear }
            return nil
        }

        var needsDateOrder: Bool {
            monthFirst != nil && dayFirst != nil && monthFirst != dayFirst
        }

        func date(for order: DateOrder) -> Date? {
            order == .monthDayYear ? monthFirst : dayFirst
        }
    }

    private struct RegisterCategory {
        let name: String
        let group: String

        init(name: String, group: String, path: String) {
            (self.name, self.group) = YNABDelimitedExport.categoryParts(name: name, group: group, path: path)
        }

        var isUnassigned: Bool {
            ["", "uncategorized", "category not needed"].contains(YNABRegisterImportParser.normalized(name))
        }

        var isMappable: Bool {
            let normalizedName = YNABRegisterImportParser.normalized(name)
            let normalizedGroup = YNABRegisterImportParser.normalized(group)
            return !isUnassigned && !isCardPayment && !isSplitParent
                && !["ready to assign", "to be budgeted", "inflow", "income"].contains(normalizedName)
                && !["inflow", "income"].contains(normalizedGroup)
        }

        var isCardPayment: Bool {
            YNABRegisterImportParser.normalized(name) == "credit card payment"
                || YNABRegisterImportParser.normalized(group) == "credit card payments"
        }

        var isSplitParent: Bool {
            YNABRegisterImportParser.normalized(name) == "split (multiple categories)"
        }
    }

    private enum SplitRole {
        case ordinary
        case parent
        case component(position: Int, total: Int)
        case unrecognized

        var isComponent: Bool {
            if case .component = self { return true }
            return false
        }

        init(category: RegisterCategory, memo: String) {
            if category.isSplitParent {
                self = .parent
                return
            }
            guard YNABRegisterImportParser.normalized(memo).hasPrefix("split (") else {
                self = .ordinary
                return
            }
            let marker = memo.dropFirst("Split (".count)
            let counters = marker.prefix(while: { $0 != ")" }).split(separator: "/", omittingEmptySubsequences: false)
            guard marker.contains(")"), counters.count == 2,
                  let position = Int(counters[0]), let total = Int(counters[1]),
                  total >= 2, (1...total).contains(position) else {
                self = .unrecognized
                return
            }
            self = .component(position: position, total: total)
        }
    }

    private struct RegisterRow {
        let row: HistoryImportRow
        let splitRole: SplitRole

        init(id: Int, fields: [String], columns: Columns, date: Date?, amounts: YNABExportAmountReader, isMalformed: Bool) {
            let account = columns.value(.account, in: fields)
            let payee = columns.value(.payee, in: fields)
            let dateText = columns.value(.date, in: fields)
            let memo = columns.value(.memo, in: fields)
            let category = RegisterCategory(
                name: columns.value(.category, in: fields),
                group: columns.value(.categoryGroup, in: fields),
                path: columns.value(.categoryPath, in: fields)
            )
            let outflowText = columns.value(.outflow, in: fields)
            let inflowText = columns.value(.inflow, in: fields)
            let outflow = amounts.magnitude(outflowText)
            let inflow = amounts.magnitude(inflowText)
            let amount: Decimal?
            if let outflow, let inflow, outflow == 0 || inflow == 0 {
                amount = inflow - outflow
            } else {
                amount = nil
            }

            let normalizedPayee = YNABRegisterImportParser.normalized(payee)
            let isOpeningBalance = ["starting balance", "opening balance"].contains(normalizedPayee)
            let isTransfer = normalizedPayee.range(
                of: #"^(?:transfer|payment)(?: to| from)?\s*:\s*\S"#, options: .regularExpression
            ) != nil

            let issue: HistoryImportValidationIssue?
            if isMalformed { issue = .malformedRecord }
            else if account.isEmpty { issue = .missingAccount }
            else if date == nil { issue = .invalidDate }
            else if payee.isEmpty { issue = .missingMerchant }
            else if amount == nil || (amount == 0 && !isOpeningBalance) { issue = .invalidAmount }
            else { issue = nil }

            let disposition: HistoryImportDisposition
            if issue != nil {
                disposition = .invalid
            } else if isOpeningBalance {
                disposition = .openingBalance
            } else if category.isCardPayment || (isTransfer && category.isUnassigned) {
                disposition = .transfer
            } else if isTransfer || ["balance adjustment", "manual balance adjustment", "reconciliation balance adjustment"].contains(normalizedPayee) {
                disposition = .needsClassification
            } else if let amount, amount < 0 {
                disposition = .ready(.purchase)
            } else {
                disposition = category.isMappable ? .ready(.refund) : .needsClassification
            }

            let amountText: String
            if let amount {
                amountText = amount < 0 ? "-\(outflowText)" : (inflowText.isEmpty ? outflowText : inflowText)
            } else {
                amountText = String(localized: "Outflow \(outflowText), inflow \(inflowText)")
            }

            let role = SplitRole(category: category, memo: memo)
            row = HistoryImportRow(
                id: id,
                account: account,
                date: date,
                amount: amount,
                merchant: payee,
                category: category.name,
                notes: memo,
                tags: "",
                disposition: disposition,
                dateText: dateText,
                amountText: amountText,
                validationIssue: issue,
                categoryGroup: category.group,
                clearingStatus: columns.value(.clearingStatus, in: fields),
                isCategoryMappable: category.isMappable,
                isSplitComponent: role.isComponent
            )
            splitRole = role
        }
    }

    private static func applyingSplitDispositions(to transactions: [RegisterRow]) -> [HistoryImportRow] {
        var rows = transactions.map(\.row)
        for index in transactions.indices {
            switch transactions[index].splitRole {
            case .parent, .unrecognized: rows[index].disposition = .unsupportedSplit
            case .ordinary, .component: break
            }
        }

        var index = 0
        while index < transactions.count {
            guard case .component(let position, let total) = transactions[index].splitRole else {
                index += 1
                continue
            }
            let first = rows[index]
            var end = index + 1
            var lastPosition = position
            while end < transactions.count, lastPosition < total,
                  case .component(let next, total) = transactions[end].splitRole,
                  next == lastPosition + 1, isSameSplitAccountAndDate(first, rows[end]) {
                lastPosition = next
                end += 1
            }

            let components = rows[index..<end]
            let parents = [index - 1, end].filter { candidate in
                guard transactions.indices.contains(candidate), case .parent = transactions[candidate].splitRole else {
                    return false
                }
                return isSameSplitAccountAndDate(first, rows[candidate]) && first.merchant == rows[candidate].merchant
            }
            let sum = components.compactMap(\.amount).reduce(Decimal.zero, +)
            let isCompletePurchase = position == 1 && components.count == total
                && components.allSatisfy {
                    $0.disposition == .ready(.purchase) && $0.isCategoryMappable && $0.merchant == first.merchant
                }
                && parents.allSatisfy { rows[$0].amount == sum && rows[$0].validationIssue == nil }

            if isCompletePurchase {
                for parent in parents { rows[parent].disposition = .splitParent }
            } else {
                for component in index..<end { rows[component].disposition = .unsupportedSplit }
            }
            index = end
        }
        return rows
    }

    private static func isSameSplitAccountAndDate(_ first: HistoryImportRow, _ second: HistoryImportRow) -> Bool {
        first.account == second.account && first.date != nil && first.date == second.date
    }
}
