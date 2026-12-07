//
//  StatementPDFImportParser.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 2/11/26.
//

import Foundation
import PDFKit

nonisolated private func statementPDFNormalizeWhitespace(_ text: String) -> String {
    text
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

nonisolated enum StatementPDFImportParserError: LocalizedError {
    case unreadableFile
    case emptyDocument
    case noTransactionsFound

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return String(localized: "The selected PDF could not be opened.")
        case .emptyDocument:
            return String(localized: "The selected PDF did not contain readable text.")
        case .noTransactionsFound:
            return String(localized: "No entry rows were found in this PDF.")
        }
    }
}

nonisolated struct StatementPDFImportParser {

    // MARK: - Public

    static func parse(url: URL) throws -> ParsedCSV {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard let document = PDFDocument(url: url) else {
            throw StatementPDFImportParserError.unreadableFile
        }

        return try parse(document: document)
    }

    static func parse(document: PDFDocument) throws -> ParsedCSV {
        try parse(lines: normalizedLines(from: document))
    }

    static func parse(lines: [String]) throws -> ParsedCSV {
        let normalized = try readableLines(lines)
        let context = StatementDateContext(lines: normalized)
        let rows = normalized.compactMap { line -> [String]? in
            guard let row = parseTransactionLine(line),
                  let date = normalizeDateToken(row.dateToken, context: context) else { return nil }
            return [date, row.description, row.amount, row.category, row.type]
        }
        return try makeCSV(rows: rows)
    }

    static func parseHistory(document: PDFDocument, dateOrder: YNABRegisterImportParser.DateOrder?) throws -> ParsedCSV {
        try parseHistory(lines: normalizedLines(from: document), dateOrder: dateOrder)
    }

    static func parseHistory(lines: [String], dateOrder: YNABRegisterImportParser.DateOrder?) throws -> ParsedCSV {
        let normalized = try readableLines(lines)
        let transactions = normalized.compactMap { parseTransactionLine($0, strictAmount: true) }
        let context = try HistoryDateContext(
            lines: normalized, transactionDates: transactions.map(\.dateToken), dateOrder: dateOrder
        )
        let rows = transactions.map { row in
            let date = context.resolve(row.dateToken).map(outputDateFormatter.string(from:)) ?? ""
            return [date, row.description, row.amount, row.category, row.type, row.dateToken]
        }
        return try makeCSV(rows: rows, includesOriginalDate: true)
    }

    private static func readableLines(_ lines: [String]) throws -> [String] {
        let normalized = lines.map(statementPDFNormalizeWhitespace).filter { !$0.isEmpty }
        guard !normalized.isEmpty else {
            throw StatementPDFImportParserError.emptyDocument
        }
        return normalized
    }

    private static func makeCSV(rows: [[String]], includesOriginalDate: Bool = false) throws -> ParsedCSV {
        guard !rows.isEmpty else {
            throw StatementPDFImportParserError.noTransactionsFound
        }
        return ParsedCSV(
            headers: ["Date", "Description", "Amount", "Category", "Type"] + (includesOriginalDate ? ["Original Date"] : []),
            rows: rows
        )
    }

    // MARK: - Parsing

    private struct ParsedTransactionRow {
        let dateToken: String
        let description: String
        let amount: String
        let category: String
        let type: String
    }

    private static func normalizedLines(from document: PDFDocument) -> [String] {
        var lines: [String] = []
        lines.reserveCapacity(max(64, document.pageCount * 40))

        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex), let text = page.string else { continue }
            for raw in text.components(separatedBy: .newlines) {
                let normalized = statementPDFNormalizeWhitespace(raw)
                if normalized.isEmpty { continue }
                lines.append(normalized)
            }
        }

        return lines
    }

    private static func parseTransactionLine(_ line: String, strictAmount: Bool = false) -> ParsedTransactionRow? {
        guard let dateMatch = matchFirst(line, regex: dateAtStartRegex) else { return nil }

        let rawDateToken = substring(from: line, nsRange: dateMatch.range(at: 1))
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let fullMatchRange = dateMatch.range(at: 0)
        let remainderStart = fullMatchRange.location + fullMatchRange.length
        guard let remainderRange = Range(NSRange(location: remainderStart, length: max(0, (line as NSString).length - remainderStart)), in: line) else {
            return nil
        }

        let remainder = statementPDFNormalizeWhitespace(String(line[remainderRange]))
        guard !remainder.isEmpty else { return nil }

        let amountMatches = matches(remainder, regex: strictAmount ? historyAmountRegex : amountRegex)
        guard !amountMatches.isEmpty else { return nil }
        guard let selectedAmountMatch = selectAmountMatch(in: remainder, matches: amountMatches) else { return nil }

        let amountToken = substring(from: remainder, nsRange: selectedAmountMatch.range(at: 0))
        guard let normalizedAmount = normalizeAmountToken(amountToken) else { return nil }

        let nsRemainder = remainder as NSString
        let ambiguousAmount = strictAmount && amountMatches.count > 1
        let descriptionRaw = ambiguousAmount
            ? remainder
            : nsRemainder.replacingCharacters(in: selectedAmountMatch.range(at: 0), with: " ")
        let description = statementPDFNormalizeWhitespace(descriptionRaw)
        guard !description.isEmpty else { return nil }
        guard description.rangeOfCharacter(from: .letters) != nil else { return nil }
        guard !looksLikeSummary(description) else { return nil }

        let numericAmount = Double(normalizedAmount) ?? 0
        let type = inferType(description: description, amount: numericAmount)

        return ParsedTransactionRow(
            dateToken: rawDateToken,
            description: description,
            amount: ambiguousAmount ? "" : normalizedAmount,
            category: "",
            type: type
        )
    }

    private static func selectAmountMatch(
        in text: String,
        matches: [NSTextCheckingResult]
    ) -> NSTextCheckingResult? {
        guard !matches.isEmpty else { return nil }
        if matches.count == 1 { return matches[0] }

        let first = matches[0]
        if first.range(at: 0).location <= 2 {
            return first
        }

        return matches[matches.count - 1]
    }

    private static func normalizeAmountToken(_ token: String) -> String? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }

        let isParenNegative = trimmed.hasPrefix("(") && trimmed.hasSuffix(")")
        let hasExplicitMinus = trimmed.contains("-")

        let normalized = trimmed
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: "+", with: "")
            .replacingOccurrences(of: "-", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let value = Double(normalized) else { return nil }

        let signedValue = (isParenNegative || hasExplicitMinus) ? -abs(value) : value
        return String(format: "%.2f", signedValue)
    }

    private static func inferType(description: String, amount: Double) -> String {
        let lower = description.lowercased()

        let adjustmentKeywords = [
            "daily cash adjustment",
            "cash adjustment",
            "adjustment"
        ]

        let incomeKeywords = [
            "payment",
            "thank you",
            "deposit",
            "direct deposit",
            "refund",
            "reversal",
            "credit"
        ]

        let expenseKeywords = [
            "purchase",
            "withdrawal",
            "fee",
            "interest",
            "debit card"
        ]

        if adjustmentKeywords.contains(where: { lower.contains($0) }) {
            return "adjustment"
        }

        if incomeKeywords.contains(where: { lower.contains($0) }) {
            return "income"
        }

        if expenseKeywords.contains(where: { lower.contains($0) }) {
            return "expense"
        }

        if amount < 0 {
            return "income"
        }

        return "expense"
    }

    private static func looksLikeSummary(_ description: String) -> Bool {
        let lower = description.lowercased()
        let summaryKeywords = [
            "total year-to-date",
            "year-to-date",
            "minimum payment due",
            "closing date",
            "payments and credits",
            "apr",
            "interest charge",
            "balance"
        ]

        return summaryKeywords.contains(where: { lower.contains($0) })
    }

    // MARK: - Date Context

    private struct HistoryDateContext {
        private let order: YNABRegisterImportParser.DateOrder
        private let referenceDate: Date?
        private let statementPeriod: ClosedRange<Date>?
        private let years: Set<Int>
        private let calendar = Calendar(identifier: .gregorian)

        init(
            lines: [String], transactionDates: [String], dateOrder: YNABRegisterImportParser.DateOrder?
        ) throws {
            let statementDateGroups = lines.compactMap { line -> [String]? in
                let lower = line.lowercased()
                guard ["for the period", "statement period", "opening/closing date", "closing date"].contains(where: lower.contains)
                else { return nil }
                return matches(line, regex: fullDateRegex).map { substring(from: line, nsRange: $0.range) }
            }
            let evidence = transactionDates + statementDateGroups.flatMap { $0 }
            let tokensWithYear = evidence.map { token in Self.hasYear(token) ? token : token + "/2000" }
            let resolvedOrder = try dateOrder ?? YNABRegisterImportParser.inferDateOrder(for: tokensWithYear)
            let datedTransactions = Self.parseFullDates(transactionDates, order: resolvedOrder)
            let statementDates = statementDateGroups.map { Self.parseFullDates($0, order: resolvedOrder) }
            let fullDates = datedTransactions + statementDates.flatMap { $0 }

            order = resolvedOrder
            let period = statementDates.first { $0.count == 2 }
            statementPeriod = period.flatMap { dates in dates.min().flatMap { start in dates.max().map { start...$0 } } }
            referenceDate = statementPeriod?.upperBound ?? statementDates.flatMap { $0 }.max() ?? datedTransactions.max()
            years = Set(fullDates.map { Calendar(identifier: .gregorian).component(.year, from: $0) })
        }

        func resolve(_ token: String) -> Date? {
            if Self.hasYear(token) { return Self.parseFullDates([token], order: order).first }
            // Without a verified year in the statement, report the row for review.
            guard !years.isEmpty else { return nil }
            let candidates = Self.parseFullDates(years.map { "\(token)/\($0)" }, order: order)
            if let statementPeriod {
                let datesInPeriod = candidates.filter(statementPeriod.contains)
                return datesInPeriod.count == 1 ? datesInPeriod.first : nil
            }
            // A single closing date can still anchor a nearby row in its verified year.
            guard let referenceDate,
                  let first = calendar.date(byAdding: .day, value: -95, to: referenceDate),
                  let last = calendar.date(byAdding: .day, value: 7, to: referenceDate) else { return nil }
            let datesNearStatement = candidates.filter { (first...last).contains($0) }
            return datesNearStatement.count == 1 ? datesNearStatement.first : nil
        }

        private static func hasYear(_ token: String) -> Bool {
            token.split(separator: "/").count == 3
        }

        private static func parseFullDates(_ tokens: [String], order: YNABRegisterImportParser.DateOrder) -> [Date] {
            // A supplied order bypasses inference, so unresolved dates remain nil.
            let dates = try? YNABRegisterImportParser.resolveDates(tokens.filter(hasYear), dateOrder: order)
            return dates?.compactMap { $0 } ?? []
        }
    }

    private struct StatementDateContext {
        let referenceDate: Date?
        let candidateYears: [Int]

        init(lines: [String]) {
            self.referenceDate = StatementDateContext.extractReferenceDate(lines: lines)
            self.candidateYears = StatementDateContext.extractCandidateYears(lines: lines)
        }

        private static func extractReferenceDate(lines: [String]) -> Date? {
            for line in lines {
                let lower = line.lowercased()

                if lower.contains("for the period"),
                   let match = matchFirst(line, regex: periodEndDateRegex) {
                    let token = substring(from: line, nsRange: match.range(at: 1))
                    if let parsed = parseDateWithYear(token) {
                        return parsed
                    }
                }

                if lower.contains("opening/closing date"),
                   let match = matchFirst(line, regex: openingClosingEndDateRegex) {
                    let token = substring(from: line, nsRange: match.range(at: 1))
                    if let parsed = parseDateWithYear(token) {
                        return parsed
                    }
                }

                if lower.contains("closing date"),
                   let match = matchFirst(line, regex: closingDateRegex) {
                    let token = substring(from: line, nsRange: match.range(at: 1))
                    if let parsed = parseDateWithYear(token) {
                        return parsed
                    }
                }
            }

            let allFullDates = extractAllFullDates(lines: lines)
            return allFullDates.max()
        }

        private static func extractCandidateYears(lines: [String]) -> [Int] {
            var out: Set<Int> = []

            for line in lines {
                let lineMatches = matches(line, regex: fullDateRegex)
                for m in lineMatches {
                    let token = substring(from: line, nsRange: m.range(at: 0))
                    if let date = parseDateWithYear(token) {
                        out.insert(Calendar.current.component(.year, from: date))
                    }
                }
            }

            return out.sorted()
        }

        private static func extractAllFullDates(lines: [String]) -> [Date] {
            var out: [Date] = []
            out.reserveCapacity(16)

            for line in lines {
                let lineMatches = matches(line, regex: fullDateRegex)
                for m in lineMatches {
                    let token = substring(from: line, nsRange: m.range(at: 0))
                    if let date = parseDateWithYear(token) {
                        out.append(date)
                    }
                }
            }

            return out
        }
    }

    private static func normalizeDateToken(_ token: String, context: StatementDateContext) -> String? {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }

        if cleaned.split(separator: "/").count == 3 {
            guard let date = parseDateWithYear(cleaned) else { return nil }
            return outputDateFormatter.string(from: date)
        }

        let parts = cleaned.split(separator: "/")
        guard parts.count == 2,
              let month = Int(parts[0]),
              let day = Int(parts[1]) else {
            return nil
        }

        let candidateYears: [Int]
        if context.candidateYears.isEmpty {
            let currentYear = Calendar.current.component(.year, from: Date())
            candidateYears = [currentYear - 1, currentYear, currentYear + 1]
        } else {
            candidateYears = context.candidateYears
        }

        let calendar = Calendar.current
        var datedCandidates: [Date] = []
        datedCandidates.reserveCapacity(candidateYears.count)

        for year in candidateYears {
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            if let date = calendar.date(from: comps) {
                datedCandidates.append(date)
            }
        }

        if datedCandidates.isEmpty { return nil }
        if datedCandidates.count == 1 {
            return outputDateFormatter.string(from: datedCandidates[0])
        }

        guard let referenceDate = context.referenceDate else {
            let best = datedCandidates.sorted { abs($0.timeIntervalSinceNow) < abs($1.timeIntervalSinceNow) }[0]
            return outputDateFormatter.string(from: best)
        }

        let referenceWithGrace = calendar.date(byAdding: .day, value: 7, to: referenceDate) ?? referenceDate
        let best = datedCandidates.sorted { lhs, rhs in
            let lhsIsFarFuture = lhs > referenceWithGrace
            let rhsIsFarFuture = rhs > referenceWithGrace

            if lhsIsFarFuture != rhsIsFarFuture {
                return rhsIsFarFuture
            }

            let lhsDistance = abs(lhs.timeIntervalSince(referenceDate))
            let rhsDistance = abs(rhs.timeIntervalSince(referenceDate))
            return lhsDistance < rhsDistance
        }[0]

        return outputDateFormatter.string(from: best)
    }

    private static func parseDateWithYear(_ token: String) -> Date? {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }

        let parts = trimmed.split(separator: "/")
        if parts.count == 3 {
            let yearPart = String(parts[2])
            if yearPart.count == 2 {
                if let date = fullDateFormatter2.date(from: trimmed) {
                    return date
                }
            } else if yearPart.count == 4 {
                if let date = fullDateFormatter4.date(from: trimmed) {
                    return date
                }
            }
        }

        if let date = fullDateFormatter2.date(from: trimmed) {
            return date
        }

        if let date = fullDateFormatter4.date(from: trimmed) {
            return date
        }

        return nil
    }

    // MARK: - Regex

    private static let dateAtStartRegex = regex(#"^\s*(\d{1,2}/\d{1,2}(?:/\d{2,4})?\*?)"#)
    private static let amountRegex = regex(#"[-+]?\$?\(?\d{1,3}(?:,\d{3})*\.\d{2}\)?"#)
    private static let historyAmountRegex = regex(#"(?<![\d.,])[-+]?\$?\(?(?:\d{1,3}(?:,\d{3})+|\d+)\.\d{2}\)?(?![\d.,])"#)
    private static let fullDateRegex = regex(#"\b\d{1,2}/\d{1,2}/\d{2,4}\b"#)
    private static let periodEndDateRegex = regex(#"(?i)for\s+the\s+period\s+\d{1,2}/\d{1,2}/\d{2,4}\s+to\s+(\d{1,2}/\d{1,2}/\d{2,4})"#)
    private static let openingClosingEndDateRegex = regex(#"(?i)opening/closing\s+date\s+\d{1,2}/\d{1,2}/\d{2,4}\s*[-–]\s*(\d{1,2}/\d{1,2}/\d{2,4})"#)
    private static let closingDateRegex = regex(#"(?i)closing\s+date\s+(\d{1,2}/\d{1,2}/\d{2,4})"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static func matchFirst(_ text: String, regex: NSRegularExpression) -> NSTextCheckingResult? {
        let nsRange = NSRange(location: 0, length: (text as NSString).length)
        return regex.firstMatch(in: text, options: [], range: nsRange)
    }

    private static func matches(_ text: String, regex: NSRegularExpression) -> [NSTextCheckingResult] {
        let nsRange = NSRange(location: 0, length: (text as NSString).length)
        return regex.matches(in: text, options: [], range: nsRange)
    }

    private static func substring(from text: String, nsRange: NSRange) -> String {
        guard let range = Range(nsRange, in: text) else { return "" }
        return String(text[range])
    }

    // MARK: - Formatters

    private static let fullDateFormatter4: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "M/d/yyyy"
        return df
    }()

    private static let fullDateFormatter2: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "M/d/yy"
        return df
    }()

    private static let outputDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone.current
        df.dateFormat = "MM/dd/yyyy"
        return df
    }()
}
