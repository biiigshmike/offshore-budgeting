import Foundation
import Testing
@testable import Offshore

struct MonarchCSVImportParserTests {
    @Test func readsPublicSampleHeadersAndQuotedMultilineNotesFromFile() throws {
        let csv = "\u{FEFF}" + [
            "Date,Merchant Name,Data Provider Description,Amount,Category,Account,Tags,Notes",
            "2026-11-30,\"Corner Market, West\",\"MARKET \"\"WEST\"\"\",\"(1,234.56)\",Groceries,Checking,\"Travel, Shared\",\"First line",
            "Second line\"",
            "2026-12-01,,BAKERY,-5.30,Groceries,Card,,"
        ].joined(separator: "\r\n")
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
        try csv.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let rows = try MonarchCSVImportParser.parse(url: url)

        #expect(rows.map(\.id) == [2, 3])
        #expect(rows[0].account == "Checking")
        #expect(rows[0].merchant == "Corner Market, West")
        #expect(rows[0].originalDescription == "MARKET \"WEST\"")
        #expect(rows[0].amount == Decimal(string: "-1234.56"))
        #expect(rows[0].tags == "Travel, Shared")
        #expect(rows[0].notes == "First line\r\nSecond line")
        #expect(rows[1].merchant == "BAKERY")
        #expect(rows.map(\.disposition) == [.ready(.purchase), .ready(.purchase)])
    }

    @Test func mapsReorderedExportColumnsAndRecognizesTransfersBothWays() throws {
        let rows = try parse("""
        Id,Account,Notes,Amount,Original Statement,Category,Merchant,Date,Tags
        002,Card,,-80,MARKET,Groceries,Corner Market,11/30/2026,
        003,Card,,30,MARKET,Groceries,Corner Market,12/01/26,Refund
        004,Checking,,-50,CARD PAYMENT,Credit Card Payment,Online Payment,2026-12-01,
        005,Card,,50,ONLINE PAYMENT,Credit Card Payment,Online Payment,2026-12-01,
        006,Checking,,1000,PAYROLL,Paycheck,Employer,2026-12-01,
        007,Checking,,15,OTHER,Uncategorized,Other,2026-12-01,
        008,Checking,,-25,SAVINGS TRANSFER,Uncategorized,Savings Transfer,2026-12-01,
        """)

        #expect(rows.map(\.sourceID) == ["002", "003", "004", "005", "006", "007", "008"])
        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.refund), .transfer, .transfer, .ready(.income), .needsClassification, .needsClassification
        ])
        #expect(rows[1].category == "Groceries")
        let day = try #require(rows[1].date)
        #expect(Calendar.current.isDate(day, inSameDayAs: try #require(rows[2].date)))
    }

    @Test func retainsInvalidRowsForReviewWithoutUsingPartialFields() throws {
        let rows = try parse("""
        Date,Merchant,Amount,Account
        2026-02-29,Market,-12.50,Checking
        2026-11-30,Market,-12.50 broken,Checking
        2026-11-30,Market,-12.50,
        2026-11-30,Market,-12.50,Checking,unexpected
        2026-11-30,Bad"Quote,-12.50,Checking
        2026-11-30,Market,-12.50,Checking
        """)

        #expect(rows.map(\.validationIssue) == [
            .invalidDate, .invalidAmount, .missingAccount, .malformedRecord, .malformedRecord, nil
        ])
        #expect(rows.dropLast().allSatisfy { $0.disposition == .invalid })
        #expect(rows.last?.disposition == .ready(.purchase))
    }

    @Test func explainsBalanceFilesAndFilesWithoutUsableTransactions() throws {
        #expect(throws: MonarchCSVImportParser.ParseError.balanceExport) {
            try parse("Date,Account,Balance\n2026-11-30,Checking,5000")
        }
        #expect(throws: MonarchCSVImportParser.ParseError.missingTransactionColumns) {
            try parse("Date,Merchant,Amount\n2026-11-30,Market,-12.50")
        }
        #expect(throws: MonarchCSVImportParser.ParseError.noUsableTransactions) {
            try parse("Date,Merchant,Amount,Account\n2026-11-30,Market,0,Checking")
        }
        #expect(throws: MonarchCSVImportParser.ParseError.noUsableTransactions) {
            try parse("Date,Merchant,Amount,Account")
        }
        #expect(throws: MonarchCSVImportParser.ParseError.duplicateTransactionColumn) {
            try parse("Date,Merchant,Amount,Amount,Account\n2026-11-30,Market,-12.50,25,Checking")
        }
    }

    @Test func readsFiveThousandTransactionsInOneFile() throws {
        let records = (1...5_000).map { "2026-11-30,Example Market,-10.25,Checking,example-\($0)" }
        let contents = (["Date,Merchant,Amount,Account,Id"] + records).joined(separator: "\n")

        let rows = try parse(contents)

        #expect(rows.count == 5_000)
        #expect(rows.first?.sourceID == "example-1")
        #expect(rows.last?.sourceID == "example-5000")
        #expect(rows.allSatisfy { $0.disposition == .ready(.purchase) })
    }

    @Test func sharedReaderMaintainsShortRowPaddingForExistingImports() throws {
        let csv = try CSVParser.parse(contents: "Date,Merchant,Amount,Category\n2026-11-30,Market,-12.50\n")

        #expect(csv.headers == ["Date", "Merchant", "Amount", "Category"])
        #expect(csv.rows == [["2026-11-30", "Market", "-12.50", ""]])
        #expect(csv.malformedRowIndices.isEmpty)
    }

    private func parse(_ contents: String) throws -> [HistoryImportRow] {
        try MonarchCSVImportParser.parse(csv: CSVParser.parse(contents: contents))
    }
}
