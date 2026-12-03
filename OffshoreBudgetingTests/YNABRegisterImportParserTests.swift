import Foundation
import Testing
@testable import Offshore

struct YNABRegisterImportParserTests {
    private let headers = [
        "Account", "Flag", "Date", "Payee", "Category Group/Category", "Category Group",
        "Category", "Memo", "Outflow", "Inflow", "Cleared"
    ]

    @Test func readsEquivalentCSVAndCommaDecimalTSV() throws {
        let records: [[String]] = [
            record(account: "Apple Card", payee: "Corner Market", group: "Everyday", category: "Groceries",
                   memo: "Weekly groceries, including pantry staples\nKeep receipt", outflow: "$80.00"),
            record(account: "Apple Card", payee: "Corner Market", group: "Everyday", category: "Groceries", inflow: "$30.00"),
            record(account: "Travel Visa", payee: "General Store", group: "Travel", category: "Supplies",
                   memo: "Split (1/2) Toiletries", outflow: "$20.00"),
            record(account: "Travel Visa", payee: "General Store", group: "Travel", category: "Snacks",
                   memo: "Split (2/2) Snacks", outflow: "$40.00"),
            record(payee: "Payday", group: "Inflow", category: "Ready to Assign", inflow: "$1,000.00"),
            record(payee: "Payment : Apple Card", outflow: "$50.00"),
            record(account: "Apple Card", payee: "Payment: Checking", inflow: "$50.00"),
            record(payee: "Starting Balance", group: "Inflow", category: "Ready to Assign", inflow: "$500.00")
        ]
        let tsvRecords = records.map { record in
            var fields = record
            for index in 8...9 {
                fields[index] = fields[index].replacingOccurrences(of: "$1,000.00", with: "kr 1.000,00")
                if fields[index].hasPrefix("$") {
                    fields[index] = "€" + fields[index].dropFirst().replacingOccurrences(of: ".", with: ",")
                }
            }
            return fields
        }
        let csv = try YNABRegisterImportParser.parse(contents: register(records))
        // The file header, rather than the extension, identifies the delimiter.
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
        try ("\u{FEFF}" + register(tsvRecords, delimiter: "\t")).write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let tsv = try YNABRegisterImportParser.parse(url: url)

        #expect(csv.map(\.disposition) == [
            .ready(.purchase), .ready(.refund), .ready(.purchase), .ready(.purchase),
            .needsClassification, .transfer, .transfer, .openingBalance
        ])
        #expect(csv.map(\.disposition) == tsv.map(\.disposition))
        #expect(csv.map(\.amount) == [-80, 30, -20, -40, 1000, -50, 50, 500])
        #expect(csv.map(\.amount) == tsv.map(\.amount))
        #expect(tsv.map(\.date) == csv.map(\.date))
        #expect(tsv.map(\.account) == csv.map(\.account))
        #expect(tsv[0].notes == records[0][7])
        #expect(tsv[0].clearingStatus == "Cleared")
        #expect(tsv[2].categoryGroup == "Travel")
        #expect(tsv[4].category == "Ready to Assign")
        #expect(!tsv[4].isCategoryMappable)
        #expect(tsv.allSatisfy { $0.sourceID == nil })
    }

    @Test func asksForAmbiguousDateOrderAndInfersFromOtherDates() throws {
        let ambiguous = record(date: "04/05/2026", payee: "Bakery", outflow: "12.10")
        let ambiguousRegister = register([ambiguous])
        #expect(throws: YNABRegisterImportParser.ParseError.ambiguousDateOrder) {
            try YNABRegisterImportParser.parse(contents: ambiguousRegister)
        }

        let monthFirst = try YNABRegisterImportParser.parse(contents: ambiguousRegister, dateOrder: .monthDayYear)
        let dayFirst = try YNABRegisterImportParser.parse(contents: ambiguousRegister, dateOrder: .dayMonthYear)
        let inferred = try YNABRegisterImportParser.parse(contents: register([
            ambiguous,
            record(date: "22/06/2026", payee: "Market", outflow: "10")
        ]))

        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.component(.day, from: try #require(monthFirst[0].date)) == 5)
        #expect(calendar.component(.day, from: try #require(dayFirst[0].date)) == 4)
        #expect(inferred[0].date == dayFirst[0].date)
    }

    @Test func holdsInvalidDatesAndAmountsWithoutSilentlyUsingPartOfARow() throws {
        let broken = register([
            record(date: "2026-02-29", payee: "Market", outflow: "5.99"),
            record(payee: "Market", outflow: "5.99 broken"),
            record(payee: "Market", outflow: "5.99", inflow: "2.00"),
            record(payee: "Market", outflow: "-5.99"),
            record(payee: "Market", outflow: "$1,2.00"),
            record(account: "", payee: "Market", outflow: "$5.99"),
            record(payee: "Market", outflow: "$5.99")
        ]) + ",unexpected"
        let valid = record(payee: "Market", outflow: "CHF 1\u{202f}234.56")
        let rows = try YNABRegisterImportParser.parse(contents: broken + "\n" + line(valid, delimiter: ","))
        #expect(rows.map(\.validationIssue) == [
            .invalidDate, .invalidAmount, .invalidAmount, .invalidAmount,
            .invalidAmount, .missingAccount, .malformedRecord, nil
        ])
        #expect(rows.last?.amount == Decimal(string: "-1234.56"))
    }

    @Test func recognizesPlanFileAndInvalidRegisterHeaders() throws {
        #expect(throws: YNABRegisterImportParser.ParseError.planExport) {
            try YNABRegisterImportParser.parse(contents: "Month\tCategory\tAssigned\tActivity\tAvailable")
        }
        #expect(throws: YNABRegisterImportParser.ParseError.missingRegisterColumns) {
            try YNABRegisterImportParser.parse(contents: "Date,Merchant,Amount,Account\n2026-11-24,Market,-20,Checking")
        }
        #expect(throws: YNABRegisterImportParser.ParseError.duplicateRegisterColumn) {
            try YNABRegisterImportParser.parse(contents: "Date,Payee,Account,Inflow,Outflow,Inflow")
        }
        #expect(throws: YNABRegisterImportParser.ParseError.noUsableTransactions) {
            try YNABRegisterImportParser.parse(contents: register([record(payee: "Market")]))
        }
    }

    @Test func skipsMatchingParentTotalAndHoldsIncompleteOrMixedSplits() throws {
        let rows = try YNABRegisterImportParser.parse(contents: register([
            record(payee: "Market", category: "Split (Multiple Categories)", outflow: "50.00"),
            record(payee: "Market", category: "Groceries", memo: "Split (1/2) Produce", outflow: "40.00"),
            record(payee: "Market", category: "Supplies", memo: "Split (2/2) Supplies", outflow: "10.00"),
            record(payee: "Other Market", category: "Groceries", memo: "Split (1/2)", outflow: "20.00"),
            record(payee: "Market", category: "Groceries", memo: "Split (1/2)", outflow: "40.00"),
            record(payee: "Transfer : Cash", memo: "Split (2/2) Cash back", outflow: "10.00"),
            record(payee: "Cafe", category: "Split (Multiple Categories)", outflow: "50.00"),
            record(payee: "Cafe", category: "Coffee", memo: "Split (1/2)", outflow: "35.00"),
            record(payee: "Cafe", category: "Snacks", memo: "Split (2/2)", outflow: "10.00"),
            record(payee: "Hardware Store", category: "Repairs", memo: "Split (1/2)", outflow: "15.00"),
            record(payee: "Other Store", category: "Tools", memo: "Split (2/2)", outflow: "10.00")
        ]))
        #expect(rows.map(\.disposition) == [
            .splitParent, .ready(.purchase), .ready(.purchase), .unsupportedSplit,
            .unsupportedSplit, .unsupportedSplit, .unsupportedSplit, .unsupportedSplit, .unsupportedSplit,
            .unsupportedSplit, .unsupportedSplit
        ])
        #expect(rows.filter { $0.disposition.allowsImport }.compactMap(\.amount).reduce(Decimal.zero, +) == -50)
    }

    @Test func flagsCategorizedTransfersAndPreservesIdenticalPurchases() throws {
        let purchase = record(payee: "Transfer Market", group: "Essentials", category: "Groceries", outflow: "25.00")
        let rows = try YNABRegisterImportParser.parse(contents: register([
            record(payee: "Transfer : Investment", group: "Goals", category: "Investing", outflow: "100.00"),
            record(payee: "Transfer from: Investment", group: "Inflow", category: "Ready to Assign", inflow: "200.00"),
            record(payee: "Transfer : Savings", category: "Category not needed", outflow: "40.00"),
            record(payee: "Starting Balance", group: "Inflow", category: "Ready to Assign", inflow: "0.00"),
            purchase,
            purchase
        ]))
        #expect(rows.map(\.disposition) == [
            .needsClassification, .needsClassification, .transfer, .openingBalance,
            .ready(.purchase), .ready(.purchase)
        ])
        #expect(rows[4].id != rows[5].id)
    }

    private func record(
        account: String = "Checking",
        date: String = "2026-11-24",
        payee: String,
        group: String = "",
        category: String = "",
        memo: String = "",
        outflow: String = "",
        inflow: String = ""
    ) -> [String] {
        let path = group.isEmpty ? category : "\(group): \(category)"
        return [account, "", date, payee, path, group, category, memo, outflow, inflow, "Cleared"]
    }

    private func line(_ fields: [String], delimiter: String) -> String {
        fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            .joined(separator: delimiter)
    }

    private func register(_ records: [[String]], delimiter: String = ",") -> String {
        ([headers] + records).map { line($0, delimiter: delimiter) }.joined(separator: "\n")
    }
}
