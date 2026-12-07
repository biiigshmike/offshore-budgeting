import Foundation

nonisolated enum YNABPlanValidationIssue: Equatable, Sendable {
    case malformedRecord
    case invalidMonth
    case missingCategory
    case invalidAssigned
    case invalidActivity
    case invalidAvailable

    var message: String {
        switch self {
        case .malformedRecord: String(localized: "The fields in this row could not be read.")
        case .invalidMonth: String(localized: "The plan month is missing or invalid.")
        case .missingCategory: String(localized: "The plan category is missing.")
        case .invalidAssigned: String(localized: "The assigned amount is missing or invalid.")
        case .invalidActivity: String(localized: "The activity amount is missing or invalid.")
        case .invalidAvailable: String(localized: "The available amount is missing or invalid.")
        }
    }
}

nonisolated struct YNABPlanImportRow: Identifiable, Equatable, Sendable {
    let id: Int
    let month: Date?
    let category: String
    let categoryGroup: String
    let assigned: Decimal?
    let activity: Decimal?
    let available: Decimal?
    let validationIssue: YNABPlanValidationIssue?
}

nonisolated enum YNABPlanImportParser {
    enum ParseError: LocalizedError, Equatable {
        case missingPlanColumns
        case duplicatePlanColumn
        case noPlanRows

        var errorDescription: String? {
            switch self {
            case .missingPlanColumns:
                String(localized: "Choose a YNAB plan CSV or TSV with Month, Category, Assigned, Activity, and Available columns.")
            case .duplicatePlanColumn:
                String(localized: "This file has duplicate plan columns. Download a fresh YNAB plan file.")
            case .noPlanRows:
                String(localized: "There are no rows in this YNAB plan file.")
            }
        }
    }

    static func parse(url: URL) throws -> [YNABPlanImportRow] {
        try parse(contents: CSVParser.readContents(url: url))
    }

    static func parse(contents: String) throws -> [YNABPlanImportRow] {
        try parse(export: YNABDelimitedExport(contents: contents))
    }

    static func parse(export: YNABDelimitedExport) throws -> [YNABPlanImportRow] {
        let columns = try Columns(headers: export.headers)
        guard !export.csv.rows.isEmpty else { throw ParseError.noPlanRows }
        let months = MonthReader()
        return export.csv.rows.enumerated().map { index, fields in
            let month = months.parse(columns.value(.month, in: fields))
            let category = YNABDelimitedExport.categoryParts(
                name: columns.value(.category, in: fields),
                group: columns.value(.categoryGroup, in: fields),
                path: columns.value(.categoryPath, in: fields)
            )
            let assigned = export.amounts.signed(columns.value(.assigned, in: fields))
            let activity = export.amounts.signed(columns.value(.activity, in: fields))
            let available = export.amounts.signed(columns.value(.available, in: fields))
            let issue: YNABPlanValidationIssue?
            if export.csv.malformedRowIndices.contains(index) { issue = .malformedRecord }
            else if month == nil { issue = .invalidMonth }
            else if category.name.isEmpty { issue = .missingCategory }
            else if assigned == nil { issue = .invalidAssigned }
            else if activity == nil { issue = .invalidActivity }
            else if available == nil { issue = .invalidAvailable }
            else { issue = nil }
            return YNABPlanImportRow(
                id: index + 2,
                month: month,
                category: category.name,
                categoryGroup: category.group,
                assigned: assigned,
                activity: activity,
                available: available,
                validationIssue: issue
            )
        }
    }

    private enum Field: String {
        case month, category, assigned, activity, available
        case categoryPath = "category group/category"
        case categoryGroup = "category group"
    }

    private struct Columns {
        let indexes: [Field: Int]

        init(headers: [String]) throws {
            var indexes: [Field: Int] = [:]
            for (index, header) in headers.enumerated() {
                guard let field = Field(rawValue: header == "budgeted" ? "assigned" : header) else { continue }
                guard indexes.updateValue(index, forKey: field) == nil else { throw ParseError.duplicatePlanColumn }
            }
            let required: [Field] = [.month, .assigned, .activity, .available]
            guard required.allSatisfy({ indexes[$0] != nil }),
                  indexes[.category] != nil || indexes[.categoryPath] != nil else {
                throw ParseError.missingPlanColumns
            }
            self.indexes = indexes
        }

        func value(_ field: Field, in fields: [String]) -> String {
            guard let index = indexes[field], fields.indices.contains(index) else { return "" }
            return fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private struct MonthReader {
        private let calendar = Calendar(identifier: .gregorian)
        private let names: [String: Int]

        init() {
            var english = Calendar(identifier: .gregorian)
            english.locale = Locale(identifier: "en_US_POSIX")
            var names: [String: Int] = [:]
            for months in [english.shortMonthSymbols, english.monthSymbols] {
                for (index, month) in months.enumerated() {
                    names[month.lowercased()] = index + 1
                }
            }
            self.names = names
        }

        func parse(_ text: String) -> Date? {
            let parts = text.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" })
            guard parts.count == 2 else { return nil }
            let month: Int?
            let year: Int?
            if parts[0].count == 4, let numericYear = Int(parts[0]) {
                year = numericYear
                month = Int(parts[1])
            } else {
                year = parts[1].count == 4 ? Int(parts[1]) : nil
                month = names[parts[0].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))]
            }
            guard let year, (1000...9999).contains(year), let month, (1...12).contains(month) else { return nil }
            return calendar.date(from: DateComponents(year: year, month: month, day: 1))
        }
    }
}
