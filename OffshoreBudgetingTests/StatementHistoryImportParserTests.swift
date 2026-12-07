import Foundation
import Testing
@testable import Offshore

struct StatementHistoryImportParserTests {
    #if DEBUG
    @Test func screenshotSamplesParseAsOneBatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let files = try ScreenshotStatementSamples.write(to: directory)
        #expect(files.map(\.lastPathComponent) == [
            ScreenshotStatementSamples.csvFilename, ScreenshotStatementSamples.pdfFilename
        ])
        let csv = try StatementHistoryImportParser.parse(url: files[0], fileID: 1)
        let pdf = try StatementHistoryImportParser.parse(url: files[1], fileID: 2)

        #expect(csv.count == 7)
        #expect(pdf.count == 5)
        #expect(Set((csv + pdf).map(\.id)).count == 12)
        #expect(csv.filter { $0.merchant == "Harbor Internet" && $0.disposition == .ready(.purchase) }.count == 3)
        #expect(pdf.filter { $0.disposition == .transfer }.count == 1)
        #expect(pdf.filter(\.statementMayUseAmountConvention).count == 3)
    }
    #endif

    @Test func preservesCSVSourceFieldsAndRequiresReviewForUnclearTypes() throws {
        let csv = try CSVParser.parse(contents: """
        Date,Account Name,Description,Category,Type,Amount,Memo
        2026-02-03,Everyday,Coffee Shop,Food,Purchase,12.50,Work meeting
        2026-02-04,Everyday,Coffee Shop,Food,Refund,-2.50,
        2026-02-05,Everyday,Credit card payment,,Credit,100,
        2026-02-06,Everyday,Direct Deposit,,Income,-1000,
        2026-02-07,Everyday,Unknown Merchant,,,-7,
        """)
        let rows = try StatementHistoryImportParser.parse(csv: csv, fileName: "card.csv", fileID: 1)
        #expect(rows.map(\.merchant) == ["Coffee Shop", "Coffee Shop", "Credit card payment", "Direct Deposit", "Unknown Merchant"])
        #expect(rows.map(\.account) == Array(repeating: "Everyday", count: 5))
        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.refund), .transfer, .needsClassification, .needsClassification
        ])
        #expect(rows.map(\.amount) == [Decimal(string: "-12.50"), Decimal(string: "2.50"), 100, -1000, -7])
        #expect(rows.map(\.statementMayUseAmountConvention) == [false, false, false, false, true])
        #expect(rows[0].category == "Food")
        #expect(rows[0].historyText == "Coffee Shop\n\nWork meeting")
        #expect(rows[0].statementFileName == "card.csv")
        #expect(rows[0].statementFileID == 1)
        #expect(rows.map(\.statementRowNumber) == [1, 2, 3, 4, 5])
        let second = try StatementHistoryImportParser.parse(csv: csv, fileName: "card.csv", fileID: 2)
        #expect(Set(rows.map(\.id)).isDisjoint(with: second.map(\.id)))
    }

    @Test func retriesAmbiguousDatesAndKeepsInvalidRowsForReview() throws {
        let csv = try CSVParser.parse(contents: """
        Date,Description,Debit,Credit
        02/03/2026,Coffee Shop,3.25,
        02/30/2026,Invalid Date,3.25,
        02/03/2026,Conflicting Amounts,3.25,3.25
        02/03/2026,,3.25,
        02/03/2026,Malformed Amount,3.25oops,
        """)
        #expect(throws: YNABRegisterImportParser.ParseError.ambiguousDateOrder) {
            try StatementHistoryImportParser.parse(csv: csv, fileName: "account.csv", fileID: 1)
        }
        let rows = try StatementHistoryImportParser.parse(
            csv: csv, fileName: "account.csv", fileID: 1, dateOrder: .dayMonthYear
        )
        let date = try #require(rows[0].date)
        #expect(Calendar.current.component(.month, from: date) == 3)
        #expect(Calendar.current.component(.day, from: date) == 2)
        #expect(rows[0].account.isEmpty)
        #expect(rows[0].amount == Decimal(string: "-3.25"))
        #expect(rows[0].disposition == .ready(.purchase))
        #expect(rows.map(\.validationIssue) == [nil, .invalidDate, .invalidAmount, .missingMerchant, .invalidAmount])
    }

    @Test func rejectsMissingAndDuplicatedTransactionColumns() throws {
        let missing = try CSVParser.parse(contents: "Date,Account Name,Amount\n2026-01-06,Everyday,12.50")
        #expect(throws: StatementHistoryImportParser.ParseError.missingColumns) {
            try StatementHistoryImportParser.parse(csv: missing, fileName: "missing.csv", fileID: 1)
        }
        let duplicate = try CSVParser.parse(contents: "Date,Description,Amount,Amount\n2026-01-06,Coffee,12.50,2")
        #expect(throws: StatementHistoryImportParser.ParseError.duplicateColumns) {
            try StatementHistoryImportParser.parse(csv: duplicate, fileName: "duplicate.csv", fileID: 1)
        }
    }

    @Test func semicolonCSVAcceptsQuotedHeadersAndDecimalComma() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try """
        "Date";"Description";"Amount";"Type"
        30/11/2025;Coffee Shop;12,50;Purchase
        """.write(to: url, atomically: true, encoding: .utf8)
        let rows = try StatementHistoryImportParser.parse(url: url, fileID: 1)
        let purchase = try #require(rows.first)
        #expect(purchase.amount == Decimal(string: "-12.50"))
        #expect(purchase.disposition == .ready(.purchase))
    }

    @Test func pdfHeuristicsCannotTurnPaymentsIntoIncome() throws {
        let extracted = try StatementPDFImportParser.parseHistory(lines: [
            "For the period 11/01/2025 to 11/30/2025",
            "11/17/2025 COFFEE SHOP 12.50",
            "11/18/2025 PAYMENT THANK YOU -100.00",
            "11/20/2025 DIRECT DEPOSIT -500.00"
        ], dateOrder: nil)
        let rows = try StatementHistoryImportParser.parse(statementPDF: extracted, fileName: "statement.pdf", fileID: 3)
        #expect(rows.map(\.disposition) == [.needsClassification, .transfer, .needsClassification])
        #expect(rows.allSatisfy { $0.account.isEmpty && $0.category.isEmpty })
        #expect(rows.map(\.amount) == [Decimal(string: "12.50"), -100, -500])
        #expect(rows.map(\.statementMayUseAmountConvention) == [true, false, false])
        #expect(rows.allSatisfy { $0.statementFileName == "statement.pdf" })
    }

    @Test func statementPDFRetriesAmbiguousDatesAndHonorsDayFirst() throws {
        let lines = [
            "For the period 01/03/2026 to 10/03/2026",
            "02/03/2026 COFFEE SHOP 12.50",
            "04/03 GROCERY STORE 20.00"
        ]
        #expect(throws: YNABRegisterImportParser.ParseError.ambiguousDateOrder) {
            try StatementPDFImportParser.parseHistory(lines: lines, dateOrder: nil)
        }
        let extracted = try StatementPDFImportParser.parseHistory(lines: lines, dateOrder: .dayMonthYear)
        let rows = try StatementHistoryImportParser.parse(statementPDF: extracted, fileName: "statement.pdf", fileID: 1)
        let calendar = Calendar(identifier: .gregorian)
        #expect(rows.compactMap(\.date).map { calendar.component(.month, from: $0) } == [3, 3])
        #expect(rows.compactMap(\.date).map { calendar.component(.day, from: $0) } == [2, 4])
        #expect(rows.map(\.dateText) == ["02/03/2026", "04/03"])
    }

    @Test func statementPDFFlagsMultipleAmountsAndDoesNotTruncateUngroupedThousands() throws {
        let extracted = try StatementPDFImportParser.parseHistory(lines: [
            "11/17/2025 TEST RENT 1200.00",
            "11/18/2025 TEST CAFE 12.50 1000.00"
        ], dateOrder: nil)
        let rows = try StatementHistoryImportParser.parse(statementPDF: extracted, fileName: "statement.pdf", fileID: 1)
        #expect(rows.count == 2)
        #expect(rows.first?.amount == 1200)
        #expect(rows.last?.validationIssue == .invalidAmount)
        #expect(rows.last?.merchant.contains("12.50 1000.00") == true)
    }

    @Test func statementPDFWithNoYearKeepsAnInvalidRowRatherThanGuessing() throws {
        let extracted = try StatementPDFImportParser.parseHistory(lines: ["11/17 COFFEE SHOP 12.50"], dateOrder: nil)
        let rows = try StatementHistoryImportParser.parse(statementPDF: extracted, fileName: "statement.pdf", fileID: 1)
        let row = try #require(rows.first)
        #expect(row.date == nil)
        #expect(row.dateText == "11/17")
        #expect(row.validationIssue == .invalidDate)
    }

    @Test func statementPDFCanResolveShortDatesOnBothSidesOfNewYear() throws {
        let extracted = try StatementPDFImportParser.parseHistory(lines: [
            "For the period 12/15/2025 to 01/14/2026",
            "12/29 COFFEE SHOP 12.50",
            "01/04 GROCERY STORE 20.00"
        ], dateOrder: nil)
        let rows = try StatementHistoryImportParser.parse(statementPDF: extracted, fileName: "statement.pdf", fileID: 1)
        let calendar = Calendar(identifier: .gregorian)
        #expect(rows.compactMap(\.date).map { calendar.component(.year, from: $0) } == [2025, 2026])
    }
}
