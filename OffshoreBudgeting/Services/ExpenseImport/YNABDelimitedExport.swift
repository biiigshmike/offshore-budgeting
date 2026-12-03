import Foundation

nonisolated struct YNABDelimitedExport {
    enum Kind {
        case register
        case plan
    }

    let csv: ParsedCSV
    let headers: [String]
    let amounts: YNABExportAmountReader

    init(contents: String) throws {
        let delimiter = Self.headerDelimiter(in: contents)
        csv = try CSVParser.parse(contents: contents, delimiter: delimiter)
        headers = csv.headers.map(Self.normalized)
        amounts = YNABExportAmountReader(decimalComma: delimiter == "\t")
    }

    var kind: Kind? {
        let names = Set(headers)
        if names.isSuperset(of: ["account", "date", "payee", "outflow", "inflow"]) { return .register }
        if names.contains("month"), !names.contains("outflow"),
           names.contains("assigned") || names.contains("budgeted") || names.isSuperset(of: ["activity", "available"]) {
            return .plan
        }
        return nil
    }

    static func categoryParts(name: String, group: String, path: String) -> (name: String, group: String) {
        let parts = path.split(separator: ":", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (
            name.isEmpty ? parts.last ?? "" : name,
            group.isEmpty && parts.count == 2 ? parts[0] : group
        )
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func headerDelimiter(in contents: String) -> Character {
        let header = contents.split(whereSeparator: \.isNewline).first {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard let header else { return "," }
        let text = String(header)
        let tabs = try? CSVParser.parse(contents: text, delimiter: "\t")
        let commas = try? CSVParser.parse(contents: text)
        return (tabs?.headers.count ?? 0) > (commas?.headers.count ?? 0) ? "\t" : ","
    }
}

nonisolated struct YNABExportAmountReader {
    private let decimalSeparator: Character
    private let expression: NSRegularExpression?

    init(decimalComma: Bool) {
        decimalSeparator = decimalComma ? "," : "."
        let decimal = decimalComma ? "," : #"\."#
        let grouping = decimalComma ? #"\."# : ","
        let integer = #"[0-9]+|[0-9]{1,3}(?:\#(grouping)[0-9]{3})+|[0-9]{1,3}(?:[ \u00a0\u202f][0-9]{3})+"#
        let affix = #"(?:[\p{L}]{1,3}\p{Sc}|\p{Sc}|[\p{L}]{2,3}\.?)"#
        let sign = #"([+\-−])"#
        let pattern = #"^(?:\#(sign)\s*)?(?:\#(affix)\s*)?(?:\#(sign)\s*)?((?:\#(integer))(?:\#(decimal)[0-9]+)?)(?:\s*\#(affix))?$"#
        expression = try? NSRegularExpression(pattern: pattern)
    }

    func magnitude(_ text: String) -> Decimal? {
        if text.isEmpty { return 0 }
        guard let value = signed(text), value >= 0 else { return nil }
        return value
    }

    func signed(_ text: String) -> Decimal? {
        let isParenthesized = text.hasPrefix("(") && text.hasSuffix(")")
        let body = isParenthesized ? text.dropFirst().dropLast() : text[...]
        // Decimal accepts prefixes, so validate the complete formatted amount.
        let range = NSRange(body.startIndex..<body.endIndex, in: body)
        guard let match = expression?.firstMatch(in: String(body), range: range),
              let numberRange = Range(match.range(at: 3), in: body) else { return nil }
        let signs = [1, 2].compactMap { index in
            Range(match.range(at: index), in: body).map { body[$0] }
        }
        guard signs.count <= 1, !isParenthesized || signs.isEmpty else { return nil }
        let digits = body[numberRange].filter { $0.isNumber || $0 == decimalSeparator }
        guard digits.count <= 38 else { return nil }
        let normalized = digits.replacingOccurrences(of: String(decimalSeparator), with: ".")
        guard let value = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return isParenthesized || signs.contains("-") || signs.contains("−") ? -value : value
    }
}
