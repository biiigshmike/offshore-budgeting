import Foundation

nonisolated struct StatementHistoryImportFile: Identifiable, Sendable {
    enum Result: Sendable {
        case ready([Row])
        case needsDateOrder
        case failed(String)
    }

    enum PurchaseSign: Hashable, Sendable {
        case negative
        case positive
    }

    struct Row: Sendable {
        let sourceLine: Int
        let account: String
        let date: Date?
        let amount: Decimal?
        let merchant: String
        let category: String
        let notes: String
        let dateText: String
        let amountText: String
        let validationIssue: HistoryImportValidationIssue?
        let disposition: HistoryImportDisposition
        let isAdjustment: Bool
        let canApplyPurchaseSign: Bool
    }

    let id: Int
    let url: URL
    let result: Result

    var name: String { url.lastPathComponent }

    static func read(
        _ url: URL, id: Int, dateOrder: YNABRegisterImportParser.DateOrder? = nil
    ) -> Self {
        let result: Result
        do {
            let rows: [Row]
            switch url.pathExtension.lowercased() {
            case "csv":
                rows = try parse(CSVParser.parse(url: url), dateOrder: dateOrder, isPDF: false)
            case "pdf":
                rows = try parse(
                    StatementPDFImportParser.parse(url: url, forHistoryReview: true),
                    dateOrder: .monthDayYear, isPDF: true
                )
            default:
                throw ReadError.unsupportedFile
            }
            result = .ready(rows)
        } catch YNABRegisterImportParser.ParseError.ambiguousDateOrder {
            result = .needsDateOrder
        } catch {
            result = .failed(error.localizedDescription)
        }
        return Self(id: id, url: url, result: result)
    }

    private enum ReadError: LocalizedError {
        case unsupportedFile
        case missingTransactionColumns
        case noTransactions

        var errorDescription: String? {
            switch self {
            case .unsupportedFile:
                String(localized: "Choose a CSV or PDF statement.")
            case .missingTransactionColumns:
                String(localized: "Choose a CSV with a date, a description or merchant, and an amount or debit and credit columns.")
            case .noTransactions:
                String(localized: "No transaction rows were found in this statement.")
            }
        }
    }

    private static func parse(
        _ csv: ParsedCSV, dateOrder: YNABRegisterImportParser.DateOrder?, isPDF: Bool
    ) throws -> [Row] {
        let columns = ExpenseCSVImportMapper.HeaderMap(headers: csv.headers, matchesExactHeaders: true)
        guard columns.supportsTransactionFields else { throw ReadError.missingTransactionColumns }
        guard !csv.rows.isEmpty else { throw ReadError.noTransactions }
        let isAppleCardCSV = !isPDF && columns.isAppleCardCSV

        let dateFields = csv.rows.map { fields in
            columns.value(in: fields, for: .postedDate, isAppleRow: false)
                ?? columns.value(in: fields, for: .date, isAppleRow: false) ?? ""
        }
        let dates = try YNABRegisterImportParser.resolveDates(dateFields.enumerated().map { index, date in
            csv.malformedRowIndices.contains(index) ? "" : date
        }, dateOrder: dateOrder)
        let amounts = YNABExportAmountReader(decimalComma: false)

        return csv.rows.enumerated().map { index, fields in
            func value(_ field: ExpenseCSVImportMapper.Field) -> String {
                columns.value(in: fields, for: field, isAppleRow: false) ?? ""
            }

            let description = value(.description)
            let originalMerchant = value(.merchant)
            let merchant = originalMerchant.isEmpty ? description : originalMerchant
            let notes = value(.notes)
            let amountText = value(.amount)
            let debitText = value(.debit)
            let creditText = value(.credit)
            let debit = debitText.isEmpty ? Decimal.zero : amounts.signed(debitText)
            let credit = creditText.isEmpty ? Decimal.zero : amounts.signed(creditText)
            let amount = resolveAmount(amountText, debit: debit, credit: credit, reader: amounts)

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

            // PDF Type is inferred by the standalone importer from text and amount sign.
            // A generated type is insufficient evidence for statement history.
            let classification = classify(
                type: isPDF ? "" : value(.type), label: description.isEmpty ? merchant : description,
                hasDebit: debit.map { $0 != 0 } ?? false,
                hasCredit: credit.map { $0 != 0 } ?? false,
                appleCardAmount: isAppleCardCSV ? amount : nil
            )
            let disposition = issue == nil ? classification.disposition : .invalid
            return Row(
                sourceLine: isPDF ? index + 1 : index + 2,
                account: value(.account), date: dates[index], amount: amount, merchant: merchant,
                category: value(.category), notes: notes.isEmpty && description != merchant ? description : notes,
                dateText: dateFields[index],
                amountText: [amountText, debitText, creditText].first { !$0.isEmpty } ?? "",
                validationIssue: issue, disposition: disposition,
                isAdjustment: issue == nil && classification.isAdjustment,
                canApplyPurchaseSign: issue == nil && classification.canApplyPurchaseSign
            )
        }
    }

    private static func resolveAmount(
        _ text: String, debit: Decimal?, credit: Decimal?, reader: YNABExportAmountReader
    ) -> Decimal? {
        guard let debit, let credit, debit == 0 || credit == 0 else { return nil }
        let split = debit == 0 ? abs(credit) : -abs(debit)
        if text.isEmpty { return split }
        guard let total = reader.signed(text), split == 0 || abs(split) == abs(total) else { return nil }
        return total
    }

    private struct Classification {
        let disposition: HistoryImportDisposition
        var isAdjustment = false
        var canApplyPurchaseSign = false
    }

    private static func classify(
        type: String, label: String, hasDebit: Bool, hasCredit: Bool, appleCardAmount: Decimal?
    ) -> Classification {
        let type = normalizedLabel(type)
        let label = normalizedLabel(label)
        if (appleCardAmount != nil && type == "payment")
            || ["transfer", "internal transfer", "card payment", "credit card payment"].contains(type)
            || label == "transfer" || label == "autopay"
            || ["transfer to", "transfer from", "internal transfer", "card payment", "credit card payment",
                "payment thank you", "payment - thank you", "automatic payment", "autopay payment",
                "applecard gsbank payment"].contains(where: label.hasPrefix) {
            return Classification(disposition: .transfer)
        }
        if ["opening balance", "beginning balance", "previous balance"].contains(type)
            || ["opening balance", "beginning balance", "previous balance"].contains(label) {
            return Classification(disposition: .openingBalance)
        }
        if type == "adjustment" || ["daily cash adjustment", "cash adjustment", "adjustment"].contains(where: label.hasPrefix) {
            return Classification(disposition: .excludedAtSource, isAdjustment: true)
        }
        if type == "pending" {
            return Classification(disposition: .pending)
        }
        if let appleCardAmount {
            if type == "credit" {
                return Classification(disposition: appleCardAmount < 0 ? .ready(.refund) : .needsClassification)
            }
            if type == "purchase", appleCardAmount < 0 {
                return Classification(disposition: .needsClassification)
            }
        }
        if ["refund", "return", "purchase return", "cashback", "cash back"].contains(type)
            || ["refund", "purchase return"].contains(where: { label == $0 || label.hasPrefix($0 + " ") }) {
            return Classification(disposition: .ready(.refund))
        }
        if ["income", "payroll", "paycheck", "direct deposit"].contains(type)
            || ["payroll", "paycheck", "direct deposit", "ach payroll"].contains(where: { label == $0 || label.hasPrefix($0 + " ") }) {
            return Classification(disposition: .ready(.income))
        }
        if ["purchase", "expense", "fee", "sale", "charge", "interest charge", "debit card"].contains(type)
            || ["purchase", "withdrawal", "interest charge"].contains(where: { label.hasPrefix($0 + " ") })
            || label.hasSuffix(" fee") {
            return Classification(disposition: .ready(.purchase))
        }

        let ambiguousWords: Set<String> = ["payment", "autopay", "deposit", "credit", "transfer", "reversal", "adjustment"]
        let flowWords = (type + " " + label).split(whereSeparator: { !$0.isLetter }).map(String.init)
        let ambiguousFlow = !ambiguousWords.isDisjoint(with: flowWords)
        if !ambiguousFlow && (hasDebit || ["debit", "withdrawal"].contains(type)) {
            return Classification(disposition: .ready(.purchase))
        }
        if let appleCardAmount {
            // Apple Card records purchases as positive charges. Untyped credits still need a review.
            let isPurchase = appleCardAmount > 0 && type.isEmpty && !ambiguousFlow && !hasCredit
            return Classification(disposition: isPurchase ? .ready(.purchase) : .needsClassification)
        }
        return Classification(disposition: .needsClassification, canApplyPurchaseSign: !ambiguousFlow && !hasCredit)
    }

    private static func normalizedLabel(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
