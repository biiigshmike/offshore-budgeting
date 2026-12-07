//
//  CSVParser.swift
//  OffshoreBudgeting
//
//  Created by Michael Brown on 1/25/26.
//

import Foundation

nonisolated struct ParsedCSV: Sendable {
    let headers: [String]
    let rows: [[String]]
    let malformedRowIndices: Set<Int>

    init(headers: [String], rows: [[String]], malformedRowIndices: Set<Int> = []) {
        self.headers = headers
        self.rows = rows
        self.malformedRowIndices = malformedRowIndices
    }
}

nonisolated enum CSVParserError: LocalizedError {
    case unreadableFile
    case empty
    case malformedHeader

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return String(localized: "The selected CSV could not be read.")
        case .empty:
            return String(localized: "The selected CSV is empty.")
        case .malformedHeader:
            return String(localized: "The CSV column headings could not be read.")
        }
    }
}

nonisolated struct CSVParser {

    static func parse(url: URL, delimiter: Character = ",") throws -> ParsedCSV {
        try parse(contents: readContents(url: url), delimiter: delimiter)
    }

    static func readContents(url: URL) throws -> String {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)

        guard
            let content =
                String(data: data, encoding: .utf8) ??
                String(data: data, encoding: .isoLatin1)
        else {
            throw CSVParserError.unreadableFile
        }

        return content
    }

    static func parse(contents: String, delimiter: Character = ",") throws -> ParsedCSV {
        let contents = contents.hasPrefix("\u{FEFF}") ? contents.dropFirst() : contents[...]
        let records = readRecords(contents, delimiter: delimiter)
        guard let header = records.first else { throw CSVParserError.empty }
        guard !header.isMalformed else { throw CSVParserError.malformedHeader }

        let headers = header.fields.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var rows: [[String]] = []
        var malformedRowIndices: Set<Int> = []
        rows.reserveCapacity(records.count - 1)

        for record in records.dropFirst() {
            if record.isMalformed || record.fields.count > headers.count {
                malformedRowIndices.insert(rows.count)
            }
            rows.append(pad(record.fields, to: headers.count))
        }

        return ParsedCSV(headers: headers, rows: rows, malformedRowIndices: malformedRowIndices)
    }

    private static func pad(_ arr: [String], to count: Int) -> [String] {
        if arr.count == count { return arr }
        if arr.count > count { return Array(arr.prefix(count)) }
        return arr + Array(repeating: "", count: count - arr.count)
    }

    private enum FieldState {
        case unquoted
        case quoted
        case closedQuote
    }

    private struct Record {
        let fields: [String]
        let isMalformed: Bool
    }

    private static func readRecords(_ contents: Substring, delimiter: Character) -> [Record] {
        var records: [Record] = []
        var fields: [String] = []
        var field = ""
        var state = FieldState.unquoted
        var isMalformed = false

        func finishField() {
            fields.append(field)
            field = ""
            state = .unquoted
        }

        func finishRecord() {
            finishField()
            let isBlank = fields.count == 1 &&
                fields[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if !isBlank || isMalformed {
                records.append(Record(fields: fields, isMalformed: isMalformed))
            }
            fields = []
            isMalformed = false
        }

        var index = contents.startIndex
        while index < contents.endIndex {
            let character = contents[index]
            let nextIndex = contents.index(after: index)

            if state == .quoted {
                if character != "\"" {
                    field.append(character)
                } else if nextIndex < contents.endIndex, contents[nextIndex] == "\"" {
                    field.append("\"")
                    index = contents.index(after: nextIndex)
                    continue
                } else {
                    state = .closedQuote
                }
            } else if character.isNewline {
                finishRecord()
            } else if character == delimiter {
                finishField()
            } else if character == "\"", state == .unquoted, field.allSatisfy(\.isWhitespace) {
                field = ""
                state = .quoted
            } else {
                if character == "\"" || (state == .closedQuote && !character.isWhitespace) {
                    isMalformed = true
                }
                field.append(character)
            }
            index = nextIndex
        }

        if state == .quoted {
            isMalformed = true
        }
        finishRecord()
        return records
    }
}
