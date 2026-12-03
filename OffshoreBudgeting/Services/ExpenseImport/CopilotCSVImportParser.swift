import Foundation

nonisolated enum CopilotCSVImportParser {
    enum ParseError: LocalizedError, Equatable {
        case missingTransactionColumns
        case duplicateTransactionColumn
        case noUsableTransactions

        var errorDescription: String? {
            switch self {
            case .missingTransactionColumns:
                String(localized: "Choose a Copilot Money transaction CSV with Date, Name, Amount, Status, Excluded, Type, and Account columns.")
            case .duplicateTransactionColumn:
                String(localized: "This file contains duplicate Copilot Money transaction columns. Download a fresh transaction CSV.")
            case .noUsableTransactions:
                String(localized: "There are no usable transactions in this Copilot Money export.")
            }
        }
    }

    static func parse(url: URL) throws -> [HistoryImportRow] {
        try parse(csv: CSVParser.parse(url: url))
    }

    static func parse(csv: ParsedCSV) throws -> [HistoryImportRow] {
        let columns = try Columns(headers: csv.headers)
        let calendar = Calendar(identifier: .gregorian)
        let rows = csv.rows.enumerated().map { index, fields in
            parseRow(
                fields,
                id: index + 2,
                columns: columns,
                calendar: calendar,
                malformed: csv.malformedRowIndices.contains(index) || fields.count > csv.headers.count
            )
        }
        guard rows.contains(where: { $0.disposition != .invalid }) else {
            throw ParseError.noUsableTransactions
        }
        return rows
    }

    private enum Field: String {
        case date, name, amount, status, category, excluded, tags, type, account, note, recurring
        case parentCategory = "parent category"
        case accountMask = "account mask"

        init?(header: String) {
            switch header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "notes": self = .note
            case "associated recurrings": self = .recurring
            case let name: self.init(rawValue: name)
            }
        }
    }

    private struct Columns {
        let indexes: [Field: Int]

        init(headers: [String]) throws {
            var indexes: [Field: Int] = [:]
            for (index, header) in headers.enumerated() {
                guard let field = Field(header: header) else { continue }
                guard indexes.updateValue(index, forKey: field) == nil else {
                    throw ParseError.duplicateTransactionColumn
                }
            }
            let required: [Field] = [.date, .name, .amount, .status, .excluded, .type, .account]
            guard required.allSatisfy({ indexes[$0] != nil }) else {
                throw ParseError.missingTransactionColumns
            }
            self.indexes = indexes
        }

        func value(_ field: Field, in fields: [String]) -> String {
            guard let index = indexes[field], fields.indices.contains(index) else { return "" }
            return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private enum PostingStatus: String {
        case posted, pending
    }

    private enum Exclusion: String {
        case included = "false"
        case excluded = "true"
    }

    private static func parseRow(
        _ fields: [String], id: Int, columns: Columns, calendar: Calendar, malformed: Bool
    ) -> HistoryImportRow {
        func value(_ field: Field) -> String { columns.value(field, in: fields) }

        let dateText = value(.date)
        let amountText = value(.amount)
        let date = readDate(dateText, calendar: calendar)
        let sourceAmount = readAmount(amountText)
        let merchant = value(.name)
        let account = value(.account)
        let statusText = value(.status)
        let status = PostingStatus(rawValue: statusText.lowercased())
        let exclusion = Exclusion(rawValue: value(.excluded).lowercased())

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
        } else if status == nil {
            issue = .invalidSourceStatus
        } else if exclusion == nil {
            issue = .invalidExclusionMarker
        } else {
            issue = nil
        }

        let disposition: HistoryImportDisposition
        if issue == nil, let sourceAmount, let status, let exclusion {
            disposition = classify(type: value(.type), amount: sourceAmount, status: status, exclusion: exclusion)
        } else {
            disposition = .invalid
        }

        return HistoryImportRow(
            id: id,
            account: account,
            date: date,
            amount: sourceAmount.map { -$0 },
            merchant: merchant,
            category: value(.category),
            originalDescription: "",
            notes: value(.note),
            tags: value(.tags),
            sourceID: nil,
            disposition: disposition,
            dateText: dateText,
            amountText: amountText,
            validationIssue: issue,
            categoryGroup: value(.parentCategory),
            accountMask: value(.accountMask),
            recurringAssociation: value(.recurring),
            sourceStatus: statusText
        )
    }

    private static func classify(
        type: String, amount: Decimal, status: PostingStatus, exclusion: Exclusion
    ) -> HistoryImportDisposition {
        if exclusion == .excluded { return .excludedAtSource }
        if status == .pending { return .pending }

        return switch type.lowercased().replacingOccurrences(of: "_", with: " ") {
        case "internal transfer": .transfer
        case "regular": .ready(amount > 0 ? .purchase : .refund)
        case "income" where amount < 0: .ready(.income)
        default: .needsClassification
        }
    }

    private static func readDate(_ text: String, calendar: Calendar) -> Date? {
        guard text.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil else { return nil }
        let parts = text.split(separator: "-")
        guard let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1000...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return components.year == year && components.month == month && components.day == day ? date : nil
    }

    private static func readAmount(_ text: String) -> Decimal? {
        // Validate before Decimal parsing so a partial or over-precision value is never imported.
        guard text.wholeMatch(of: #/[+-]?[0-9]+(?:\.[0-9]+)?/#) != nil,
              text.utf8.count(where: { (48...57).contains($0) }) <= 38,
              let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              amount != 0 else { return nil }
        return amount
    }
}
