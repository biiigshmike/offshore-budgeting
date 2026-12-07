import Foundation
import PDFKit

nonisolated enum StatementHistoryImportParser {
    typealias DateOrder = YNABRegisterImportParser.DateOrder

    enum ParseError: LocalizedError, Equatable {
        case unsupportedFile
        case unreadableFile
        case fileTooLarge
        case missingColumns
        case duplicateColumns
        case noTransactions
        case paystub

        var errorDescription: String? {
            switch self {
            case .unsupportedFile:
                String(localized: "Choose a CSV or PDF statement.")
            case .unreadableFile:
                String(localized: "The selected statement could not be read.")
            case .fileTooLarge:
                String(localized: "This statement is too large. Try a smaller export.")
            case .missingColumns:
                String(localized: "Choose a CSV with a date, a description or merchant, and an amount or debit and credit columns.")
            case .duplicateColumns:
                String(localized: "This CSV has duplicate transaction columns.")
            case .noTransactions:
                String(localized: "No transaction rows were found in this statement.")
            case .paystub:
                String(localized: "Choose a bank or card statement PDF instead of a paystub.")
            }
        }
    }

    private static let maximumFileBytes = 32 * 1_024 * 1_024
    private static let maximumPDFPages = 250
    private static let maximumRowsPerFile = 25_000

    static func parse(url: URL, fileID: Int, dateOrder: DateOrder? = nil) throws -> [HistoryImportRow] {
        let fileName = url.lastPathComponent
        switch url.pathExtension.lowercased() {
        case "csv":
            let data = try readFile(at: url)
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                throw ParseError.unreadableFile
            }
            let delimiter = csvDelimiter(in: text)
            return try parse(
                csv: CSVParser.parse(contents: text, delimiter: delimiter),
                fileName: fileName, fileID: fileID, dateOrder: dateOrder, decimalComma: delimiter == ";"
            )
        case "pdf":
            guard let document = PDFDocument(data: try readFile(at: url)) else { throw ParseError.unreadableFile }
            guard document.pageCount <= maximumPDFPages else { throw ParseError.fileTooLarge }
            if let text = document.string, (try? PaystubPDFImportParser.parse(text: text)) != nil {
                throw ParseError.paystub
            }
            return try parse(
                statementPDF: StatementPDFImportParser.parseHistory(document: document, dateOrder: dateOrder),
                fileName: fileName, fileID: fileID
            )
        default:
            throw ParseError.unsupportedFile
        }
    }

    static func parse(
        csv: ParsedCSV, fileName: String, fileID: Int, dateOrder: DateOrder? = nil
    ) throws -> [HistoryImportRow] {
        try parse(csv: csv, fileName: fileName, fileID: fileID, dateOrder: dateOrder, decimalComma: false)
    }

    static func parse(statementPDF csv: ParsedCSV, fileName: String, fileID: Int) throws -> [HistoryImportRow] {
        try parse(csv: csv, fileName: fileName, fileID: fileID, dateOrder: .monthDayYear, trustTypeColumn: false)
    }

    private static func parse(
        csv: ParsedCSV,
        fileName: String,
        fileID: Int,
        dateOrder: DateOrder?,
        decimalComma: Bool = false,
        trustTypeColumn: Bool = true
    ) throws -> [HistoryImportRow] {
        // Each file occupies a disjoint interval of IDs in a multi-file review.
        let stride = maximumRowsPerFile + 1
        guard (0...(Int.max / stride - 1)).contains(fileID), csv.rows.count <= maximumRowsPerFile else {
            throw ParseError.fileTooLarge
        }
        let columns = try Columns(csv.headers)
        guard !csv.rows.isEmpty else { throw ParseError.noTransactions }

        let dates = try YNABRegisterImportParser.resolveDates(
            csv.rows.enumerated().map { index, fields in
                csv.malformedRowIndices.contains(index) ? "" : columns.value(columns.date, in: fields)
            },
            dateOrder: dateOrder
        )
        let amounts = YNABExportAmountReader(decimalComma: decimalComma)
        return csv.rows.enumerated().map { index, fields in
            let description = columns.value(columns.description, in: fields)
            let originalMerchant = columns.value(columns.merchant, in: fields)
            let merchant = originalMerchant.isEmpty ? description : originalMerchant
            let explicitNote = columns.value(columns.note, in: fields)
            let note = explicitNote.isEmpty && description != merchant ? description : explicitNote
            let type = trustTypeColumn ? normalized(columns.value(columns.type, in: fields)) : ""
            let amountText = columns.value(columns.amount, in: fields)
            let debitText = columns.value(columns.debit, in: fields)
            let creditText = columns.value(columns.credit, in: fields)
            let hasDebit = readerHasNonzeroAmount(debitText, reader: amounts)
            let hasCredit = readerHasNonzeroAmount(creditText, reader: amounts)
            let amount = readAmount(amountText, debit: debitText, credit: creditText, reader: amounts)
            let issue: HistoryImportValidationIssue?
            if csv.malformedRowIndices.contains(index) {
                issue = .malformedRecord
            } else if dates[index] == nil {
                issue = .invalidDate
            } else if amount == nil || amount == 0 {
                issue = .invalidAmount
            } else if merchant.isEmpty {
                issue = .missingMerchant
            } else {
                issue = nil
            }
            let transactionLabel = description.isEmpty ? merchant : description
            let hasAmbiguousLabel = ambiguousFlowLabel(transactionLabel)
            let disposition = issue == nil
                ? classify(type: type, description: transactionLabel, hasDebit: hasDebit, hasAmbiguousLabel: hasAmbiguousLabel)
                : .invalid
            return HistoryImportRow(
                id: fileID * stride + index + 1,
                account: columns.value(columns.account, in: fields),
                date: dates[index],
                amount: amount.map { signedAmount($0, for: disposition) },
                merchant: merchant,
                category: columns.value(columns.category, in: fields),
                notes: note,
                tags: "",
                disposition: disposition,
                dateText: columns.value(columns.originalDate ?? columns.date, in: fields),
                amountText: [amountText, debitText, creditText].first { !$0.isEmpty } ?? "",
                validationIssue: issue,
                preservesSourceNote: !note.isEmpty,
                statementFileName: fileName,
                statementFileID: fileID,
                statementRowNumber: index + 1,
                statementMayUseAmountConvention: disposition == .needsClassification
                    && type.isEmpty && !hasAmbiguousLabel && !hasDebit && !hasCredit
            )
        }
    }

    private static func classify(
        type: String, description: String, hasDebit: Bool, hasAmbiguousLabel: Bool
    ) -> HistoryImportDisposition {
        let words = normalized(description)
        let definiteTransferTypes: Set<String> = ["transfer", "card payment", "credit card payment", "internal transfer"]
        let definiteTransferLabels = ["credit card payment", "card payment", "payment thank you", "payment - thank you",
                                      "internal transfer", "transfer to", "transfer from", "autopay payment"]
        if definiteTransferTypes.contains(type) || definiteTransferLabels.contains(where: { words.hasPrefix($0) }) {
            return .transfer
        }
        if type == "opening balance" || words == "opening balance" { return .openingBalance }
        if type == "pending" { return .pending }
        if ["purchase", "expense", "fee", "charge", "interest charge"].contains(type) { return .ready(.purchase) }
        if ["refund", "purchase return", "cashback"].contains(type) || words.hasPrefix("refund ") {
            return .ready(.refund)
        }
        if hasDebit && !hasAmbiguousLabel && ["", "debit", "withdrawal"].contains(type) {
            return .ready(.purchase)
        }
        // A sign alone cannot distinguish a refund, transfer, or deposit. Income
        // also needs confirmation. PDF parser types are heuristic and ignored here.
        return .needsClassification
    }

    private static func ambiguousFlowLabel(_ label: String) -> Bool {
        let words = normalized(label)
        return ["deposit", "payroll", "paycheck", "payment", "credit", "transfer", "refund", "reversal",
                "adjustment", "opening balance", "autopay"].contains(where: words.contains)
    }

    private static func readerHasNonzeroAmount(_ value: String, reader: YNABExportAmountReader) -> Bool {
        if let amount = reader.signed(value) { return amount != 0 }
        return false
    }

    private static func signedAmount(_ amount: Decimal, for disposition: HistoryImportDisposition) -> Decimal {
        switch disposition {
        case .ready(.purchase): -abs(amount)
        case .ready(.refund), .ready(.income): abs(amount)
        default: amount
        }
    }

    private static func readAmount(_ amount: String, debit: String, credit: String, reader: YNABExportAmountReader) -> Decimal? {
        let debitValue = debit.isEmpty ? Decimal.zero : reader.signed(debit)
        let creditValue = credit.isEmpty ? Decimal.zero : reader.signed(credit)
        guard let debitValue, let creditValue, debitValue == 0 || creditValue == 0 else { return nil }
        let splitValue = debitValue == 0 ? abs(creditValue) : -abs(debitValue)
        guard !amount.isEmpty else { return splitValue }
        guard let total = reader.signed(amount), splitValue == 0 || abs(total) == abs(splitValue) else { return nil }
        return splitValue == 0 ? total : splitValue
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func csvDelimiter(in text: String) -> Character {
        guard let line = text.split(whereSeparator: \.isNewline).first(where: { !normalized(String($0)).isEmpty }),
              line.contains(";") else { return "," }
        let header = String(line)
        let commas = (try? CSVParser.parse(contents: header).headers.count) ?? 0
        let semicolons = (try? CSVParser.parse(contents: header, delimiter: ";").headers.count) ?? 0
        return semicolons > commas ? ";" : ","
    }

    private static func readFile(at url: URL) throws -> Data {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            var data = Data()
            while let chunk = try file.read(upToCount: min(262_144, maximumFileBytes + 1 - data.count)),
                  !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= maximumFileBytes else { throw ParseError.fileTooLarge }
            }
            return data
        } catch let error as ParseError {
            throw error
        } catch {
            throw ParseError.unreadableFile
        }
    }

    private struct Columns {
        let date: Int
        let originalDate: Int?
        let description: Int?
        let merchant: Int?
        let amount: Int?
        let debit: Int?
        let credit: Int?
        let account: Int?
        let category: Int?
        let note: Int?
        let type: Int?

        init(_ headers: [String]) throws {
            let locations = Dictionary(grouping: headers.indices) { normalized(headers[$0]) }
            func find(_ names: [String]) throws -> Int? {
                for name in names {
                    guard let indexes = locations[name] else { continue }
                    guard indexes.count == 1 else { throw ParseError.duplicateColumns }
                    return indexes[0]
                }
                return nil
            }
            description = try find(["description", "transaction description", "details", "memo", "name"])
            merchant = try find(["merchant", "merchant name", "payee"])
            amount = try find(["amount", "amount (usd)", "amt", "transaction amount", "total", "value"])
            debit = try find(["debit", "withdrawal", "outflow", "charge", "debit amount", "withdrawals"])
            credit = try find(["credit", "deposit", "inflow", "credit amount", "deposits"])
            account = try find(["account", "account name", "card", "card name"])
            category = try find(["category", "classification"])
            note = try find(["notes", "note", "memo"])
            type = try find(["transaction type", "type"])
            originalDate = try find(["original date"])
            guard let date = try find(["posted date", "posting date", "transaction date", "date", "posted"]),
                  merchant != nil || description != nil,
                  amount != nil || debit != nil || credit != nil else { throw ParseError.missingColumns }
            self.date = date
        }

        func value(_ column: Int?, in fields: [String]) -> String {
            guard let column, fields.indices.contains(column) else { return "" }
            return fields[column].trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
