import Foundation

nonisolated enum MonarchImportKind: String, CaseIterable, Hashable, Sendable {
    case purchase
    case refund
    case income
}

nonisolated enum MonarchImportDisposition: Equatable, Sendable {
    case ready(MonarchImportKind)
    case needsClassification
    case invalid
    case transfer
}

nonisolated enum MonarchImportValidationIssue: Equatable, Sendable {
    case malformedRecord
    case missingAccount
    case invalidDate
    case invalidAmount
    case missingMerchant

    var message: String {
        switch self {
        case .malformedRecord: String(localized: "The CSV fields in this row could not be read.")
        case .missingAccount: String(localized: "The source account is missing.")
        case .invalidDate: String(localized: "The transaction date is missing or invalid.")
        case .invalidAmount: String(localized: "The transaction amount is invalid or zero.")
        case .missingMerchant: String(localized: "The merchant and original description are both missing.")
        }
    }
}

nonisolated struct MonarchImportRow: Identifiable, Equatable, Sendable {
    let id: Int
    let account: String
    let date: Date?
    let amount: Decimal?
    let merchant: String
    let category: String
    let originalDescription: String
    let notes: String
    let tags: String
    let sourceID: String?
    let disposition: MonarchImportDisposition
    let dateText: String
    let amountText: String
    let validationIssue: MonarchImportValidationIssue?
}

nonisolated enum MonarchCSVImportParser {
    enum ParseError: LocalizedError, Equatable {
        case balanceExport
        case missingTransactionColumns
        case duplicateTransactionColumn
        case noUsableTransactions

        var errorDescription: String? {
            switch self {
            case .balanceExport:
                String(localized: "This file contains account balances. Download transactions from Monarch and choose that CSV.")
            case .missingTransactionColumns:
                String(localized: "Choose a Monarch transaction CSV with Date, Amount, Account, and a merchant or original description column.")
            case .duplicateTransactionColumn:
                String(localized: "This file contains duplicate Monarch transaction columns. Download a fresh transaction CSV.")
            case .noUsableTransactions:
                String(localized: "There are no usable transactions in this file. Check that the export includes dated transactions with amounts and accounts.")
            }
        }
    }

    static func parse(url: URL) throws -> [MonarchImportRow] {
        try parse(csv: CSVParser.parse(url: url))
    }

    static func parse(csv: ParsedCSV) throws -> [MonarchImportRow] {
        let headers = csv.headers.map(normalized)
        if headers.contains("balance"), !headers.contains("amount") {
            throw ParseError.balanceExport
        }
        let columns = try Columns(headers: headers)
        let dates = DateReader()
        let rows = csv.rows.enumerated().map { index, fields in
            parseRow(
                fields,
                id: index + 2,
                malformed: csv.malformedRowIndices.contains(index) || fields.count > headers.count,
                columns: columns,
                dates: dates
            )
        }
        guard rows.contains(where: { $0.disposition != .invalid }) else {
            throw ParseError.noUsableTransactions
        }
        return rows
    }

    private struct Columns {
        let date: Int
        let amount: Int
        let account: Int
        let merchant: Int?
        let originalDescription: Int?
        let category: Int?
        let notes: Int?
        let tags: Int?
        let id: Int?

        init(headers: [String]) throws {
            func column(_ names: String...) throws -> Int? {
                let matches = headers.indices.filter { names.contains(headers[$0]) }
                guard matches.count <= 1 else { throw ParseError.duplicateTransactionColumn }
                return matches.first
            }

            merchant = try column("merchant", "merchant name")
            originalDescription = try column("original statement", "data provider description", "original description")
            guard let date = try column("date"),
                  let amount = try column("amount"),
                  let account = try column("account", "account name"),
                  merchant != nil || originalDescription != nil else {
                throw ParseError.missingTransactionColumns
            }
            self.date = date
            self.amount = amount
            self.account = account
            category = try column("category")
            notes = try column("notes", "note")
            tags = try column("tags")
            id = try column("id", "transaction id")
        }
    }

    private static func parseRow(
        _ fields: [String],
        id: Int,
        malformed: Bool,
        columns: Columns,
        dates: DateReader
    ) -> MonarchImportRow {
        func value(_ index: Int?) -> String {
            guard let index, fields.indices.contains(index) else { return "" }
            return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let dateText = value(columns.date)
        let amountText = value(columns.amount)
        let account = value(columns.account)
        let date = dates.parse(dateText)
        let amount = parseAmount(amountText)
        let originalDescription = value(columns.originalDescription)
        let merchant = value(columns.merchant)
        let displayMerchant = merchant.isEmpty ? originalDescription : merchant
        let category = value(columns.category)
        let tags = value(columns.tags)
        let sourceID = value(columns.id)

        let validationIssue: MonarchImportValidationIssue?
        let disposition: MonarchImportDisposition
        if malformed {
            validationIssue = .malformedRecord
            disposition = .invalid
        } else if account.isEmpty {
            validationIssue = .missingAccount
            disposition = .invalid
        } else if date == nil {
            validationIssue = .invalidDate
            disposition = .invalid
        } else if let amount {
            validationIssue = displayMerchant.isEmpty ? .missingMerchant : nil
            disposition = displayMerchant.isEmpty ? .invalid : classify(
                amount: amount,
                category: category,
                merchant: merchant,
                originalDescription: originalDescription,
                tags: tags
            )
        } else {
            validationIssue = .invalidAmount
            disposition = .invalid
        }

        return MonarchImportRow(
            id: id,
            account: account,
            date: date,
            amount: amount,
            merchant: displayMerchant,
            category: category,
            originalDescription: originalDescription,
            notes: value(columns.notes),
            tags: tags,
            sourceID: sourceID.isEmpty ? nil : sourceID,
            disposition: disposition,
            dateText: dateText,
            amountText: amountText,
            validationIssue: validationIssue
        )
    }

    private static func classify(
        amount: Decimal,
        category: String,
        merchant: String,
        originalDescription: String,
        tags: String
    ) -> MonarchImportDisposition {
        let category = normalized(category)
        if category == "transfer" || category == "credit card payment" {
            return .transfer
        }

        let transferHints = ["transfer", "credit card payment", "card payment", "payment thank you", "opening balance", "starting balance"]
        if ["buy", "sell", "balance adjustment"].contains(category) ||
            [category, merchant, originalDescription].map(normalized).contains(where: { text in
                transferHints.contains(where: text.contains)
            }) {
            return .needsClassification
        }

        let isIncome = ["income", "paycheck", "payroll", "bonus", "business income", "other income", "interest income"].contains(category)
        let isRefund = category == "refund" || tags.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { normalized(String($0)) }
            .contains("refund")
        if amount < 0 {
            return isIncome || isRefund ? .needsClassification : .ready(.purchase)
        }
        if isIncome == isRefund {
            return .needsClassification
        }
        return .ready(isIncome ? .income : .refund)
    }

    private static func parseAmount(_ text: String) -> Decimal? {
        // Validate the entire field before Decimal parsing, which accepts numeric prefixes.
        var magnitude = text
        let hasParentheses = magnitude.hasPrefix("(") && magnitude.hasSuffix(")")
        if hasParentheses {
            magnitude = String(magnitude.dropFirst().dropLast())
        }
        let isNegative = magnitude.hasPrefix("-") || hasParentheses
        if !hasParentheses, magnitude.hasPrefix("-") || magnitude.hasPrefix("+") {
            magnitude.removeFirst()
        }
        if magnitude.hasPrefix("$") {
            magnitude.removeFirst()
        }
        guard magnitude.range(
            of: #"^(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]+)?$"#,
            options: .regularExpression
        ) != nil,
            let amount = Decimal(
                string: magnitude.replacingOccurrences(of: ",", with: ""),
                locale: Locale(identifier: "en_US_POSIX")
            ),
            amount > 0 else { return nil }
        return isNegative ? -amount : amount
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private struct DateReader {
        private let calendar = Calendar(identifier: .gregorian)
        private let monthNameFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.dateFormat = "MMMM d, yyyy"
            formatter.isLenient = false
            return formatter
        }()

        func parse(_ text: String) -> Date? {
            if text.contains("-") {
                let parts = text.split(separator: "-", omittingEmptySubsequences: false)
                guard parts.count == 3, parts[0].count == 4,
                      let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
                return date(year: year, month: month, day: day)
            }
            if text.contains("/") {
                let parts = text.split(separator: "/", omittingEmptySubsequences: false)
                guard parts.count == 3, [2, 4].contains(parts[2].count),
                      let month = Int(parts[0]), let day = Int(parts[1]), let rawYear = Int(parts[2]) else { return nil }
                let year = parts[2].count == 4 ? rawYear : (rawYear < 70 ? 2000 : 1900) + rawYear
                return date(year: year, month: month, day: day)
            }
            return monthNameFormatter.date(from: text)
        }

        private func date(year: Int, month: Int, day: Int) -> Date? {
            guard (1000...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
                  let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            guard parts.year == year, parts.month == month, parts.day == day else { return nil }
            return date
        }
    }
}
