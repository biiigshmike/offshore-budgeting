import Foundation

nonisolated enum RocketMoneyCSVImportParser {
    enum ParseError: LocalizedError, Equatable {
        case missingTransactionColumns
        case duplicateTransactionColumn
        case noTransactions

        var errorDescription: String? {
            switch self {
            case .missingTransactionColumns:
                String(localized: "Choose a Rocket Money transaction CSV with Date, Account Name, Name, Amount, Category, and Ignored From columns.")
            case .duplicateTransactionColumn:
                String(localized: "This file contains duplicate Rocket Money transaction columns. Download a fresh transaction CSV.")
            case .noTransactions:
                String(localized: "There are no transactions in this Rocket Money export.")
            }
        }
    }

    static func parse(url: URL) throws -> [HistoryImportRow] {
        try parse(csv: CSVParser.parse(url: url))
    }

    static func parse(csv: ParsedCSV) throws -> [HistoryImportRow] {
        let columns = try Columns(headers: csv.headers)
        guard !csv.rows.isEmpty else { throw ParseError.noTransactions }
        let calendar = Calendar(identifier: .gregorian)
        var accountIDs: [AccountIdentity: Int] = [:]
        var rows = csv.rows.enumerated().map { index, fields in
            parseRow(
                fields,
                id: index + 2,
                columns: columns,
                calendar: calendar,
                malformed: csv.malformedRowIndices.contains(index) || fields.count > csv.headers.count,
                accountIDs: &accountIDs
            )
        }

        // Rocket Money puts a refund in the original purchase's category.
        var firstPurchases: [RefundMatch: Date] = [:]
        for row in rows where row.disposition == .ready(.purchase) {
            guard let match = RefundMatch(row), let date = row.date else { continue }
            firstPurchases[match] = min(firstPurchases[match] ?? date, date)
        }
        for index in rows.indices where rows[index].disposition == .needsClassification {
            let row = rows[index]
            guard let amount = row.amount, amount > 0,
                  let match = RefundMatch(row), let purchaseDate = firstPurchases[match],
                  let date = row.date, purchaseDate <= date else { continue }
            rows[index].disposition = .ready(.refund)
        }
        return rows
    }

    private enum Field: String {
        case date, name, amount, category, note
        case account = "account name"
        case accountNumber = "account number"
        case accountType = "account type"
        case institution = "institution name"
        case customName = "custom name"
        case ignoredFrom = "ignored from"
        case tags = "transaction tags"
    }

    private struct Columns {
        let indexes: [Field: Int]

        init(headers: [String]) throws {
            var indexes: [Field: Int] = [:]
            for (index, header) in headers.enumerated() {
                guard let field = Field(rawValue: header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                    continue
                }
                guard indexes.updateValue(index, forKey: field) == nil else { throw ParseError.duplicateTransactionColumn }
            }
            let required: [Field] = [.date, .account, .name, .amount, .category, .ignoredFrom]
            guard required.allSatisfy({ indexes[$0] != nil }) else { throw ParseError.missingTransactionColumns }
            self.indexes = indexes
        }

        func value(_ field: Field, in fields: [String]) -> String {
            guard let index = indexes[field], fields.indices.contains(index) else { return "" }
            return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    // Full numbers only distinguish accounts during parsing. Rows carry a file-local ID and a mask.
    private struct AccountIdentity: Hashable {
        let name: String
        let institution: String
        let type: String
        let number: String
    }

    private struct RefundMatch: Hashable {
        let accountID: Int
        let merchant: String
        let category: String

        init?(_ row: HistoryImportRow) {
            let category = normalized(row.category)
            guard let accountID = row.sourceAccountID,
                  !["", "uncategorized", "reimbursement", "reimbursements"].contains(category) else { return nil }
            self.accountID = accountID
            self.merchant = normalized(row.merchant)
            self.category = category
        }
    }

    private static func parseRow(
        _ fields: [String], id: Int, columns: Columns, calendar: Calendar,
        malformed: Bool, accountIDs: inout [AccountIdentity: Int]
    ) -> HistoryImportRow {
        func value(_ field: Field) -> String { columns.value(field, in: fields) }

        let dateText = value(.date)
        let amountText = value(.amount)
        let date = readDate(dateText, calendar: calendar)
        let sourceAmount = readAmount(amountText)
        let customName = value(.customName)
        let merchant = customName.isEmpty ? value(.name) : customName
        let accountNumber = value(.accountNumber)
        let digits = accountNumber.filter { $0.isASCII && $0.isNumber }
        let mask = digits.count >= 4 ? "•••• \(digits.suffix(4))" : ""
        let account = maskedAccountLabel(value(.account), number: accountNumber, digits: digits, mask: mask)
        let institution = maskedAccountLabel(value(.institution), number: accountNumber, digits: digits, mask: mask)
        let accountID: Int?
        if account.isEmpty {
            accountID = nil
        } else {
            let identity = AccountIdentity(
                name: normalized(account), institution: normalized(institution),
                type: normalized(value(.accountType)), number: digits
            )
            let id = accountIDs[identity] ?? accountIDs.count
            accountIDs[identity] = id
            accountID = id
        }

        let issue: HistoryImportValidationIssue?
        if malformed {
            issue = .malformedRecord
        } else if account.isEmpty {
            issue = .missingAccount
        } else if merchant.isEmpty {
            issue = .missingMerchant
        } else if date == nil {
            issue = .invalidDate
        } else if sourceAmount == nil {
            issue = .invalidAmount
        } else {
            issue = nil
        }

        let category = value(.category)
        let disposition: HistoryImportDisposition
        if issue == nil, let sourceAmount {
            disposition = classify(category: normalized(category), amount: sourceAmount, ignoredFrom: normalized(value(.ignoredFrom)))
        } else {
            disposition = .invalid
        }

        return HistoryImportRow(
            id: id, account: account, date: date, amount: sourceAmount.map { -$0 },
            merchant: merchant, category: category, notes: value(.note), tags: value(.tags),
            disposition: disposition, dateText: dateText, amountText: amountText, validationIssue: issue,
            accountMask: mask, accountInstitution: institution, sourceAccountID: accountID,
            preservesSourceNote: true
        )
    }

    private static func classify(category: String, amount: Decimal, ignoredFrom: String) -> HistoryImportDisposition {
        if !["", "none", "false", "no", "0", "not ignored"].contains(ignoredFrom)
            || ["ignore", "ignored"].contains(category) { return .excludedAtSource }

        return switch category {
        case "transfer", "transfers", "internal transfer", "internal transfers", "credit card payment", "credit card payments":
            .transfer
        case "income", "paycheck", "paychecks", "payroll", "salary":
            amount < 0 ? .ready(.income) : .needsClassification
        case "refund", "refunds":
            amount < 0 ? .ready(.refund) : .needsClassification
        case "reimbursement", "reimbursements":
            .needsClassification
        default:
            amount > 0 ? .ready(.purchase) : .needsClassification
        }
    }

    private static func maskedAccountLabel(_ label: String, number: String, digits: String, mask: String) -> String {
        guard digits.count > 4 else { return label }
        return label.replacingOccurrences(of: number, with: mask).replacingOccurrences(of: digits, with: mask)
    }

    private static func normalized(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    private static func readDate(_ value: String, calendar: Calendar) -> Date? {
        let parts: (Substring, Substring, Substring)
        if let match = value.wholeMatch(of: #/([0-9]{4})-([0-9]{2})-([0-9]{2})/#) {
            parts = (match.1, match.2, match.3)
        } else if let match = value.wholeMatch(of: #/([0-9]{1,2})\/([0-9]{1,2})\/([0-9]{4})/#) {
            parts = (match.3, match.1, match.2)
        } else {
            return nil
        }
        guard let year = Int(parts.0), let month = Int(parts.1), let day = Int(parts.2),
              (1000...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return components.year == year && components.month == month && components.day == day ? date : nil
    }

    private static func readAmount(_ value: String) -> Decimal? {
        guard value.wholeMatch(of: #/[+-]?(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)(?:\.[0-9]+)?/#) != nil,
              value.utf8.count(where: { (48...57).contains($0) }) <= 38,
              let amount = Decimal(string: value.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")),
              amount != 0 else { return nil }
        return amount
    }
}
