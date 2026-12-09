import Foundation
import Testing
@testable import Offshore

struct StatementHistoryImportFileTests {
    @Test func preservesAccountsAndSeparatesClearTransactionsFromAmbiguousFlows() throws {
        let url = try writeCSV("""
            Transaction Date,Account Name,Merchant Name,Amount,Transaction Type,Category,Notes
            2026-01-04,Checking,Employer,1000.00,Income,,Payday
            2026-01-05,Credit Card,Market,25.25,Purchase,Groceries,
            2026-01-06,Credit Card,Market,-5.25,Refund,Groceries,
            2026-01-07,,Bookshop,-32.00,,Books,
            2026-01-08,Checking,ACH Deposit,60.00,,,
            2026-01-09,Checking,Card Payment,-100.00,,,
            2026-01-10,Checking,Opening Balance,150.00,,,
            2026-01-11,Checking,Daily Cash Adjustment,2.00,,,
            """)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = StatementHistoryImportFile.read(url, id: 12)
        let rows = try readyRows(file)

        #expect(file.id == 12)
        #expect(rows.map(\.sourceLine) == Array(2...9))
        #expect(rows.map(\.account) == ["Checking", "Credit Card", "Credit Card", "", "Checking", "Checking", "Checking", "Checking"])
        #expect(rows.map(\.disposition) == [
            .ready(.income), .ready(.purchase), .ready(.refund), .needsClassification,
            .needsClassification, .transfer, .openingBalance, .excludedAtSource
        ])
        #expect(rows[0].notes == "Payday")
        #expect(rows[1].category == "Groceries")
        #expect(rows[2].amount == Decimal(string: "-5.25"))
        #expect(rows.filter(\.canApplyPurchaseSign).map(\.merchant) == ["Bookshop"])
        #expect(rows[7].isAdjustment)
    }

    @Test func recognizesMixedSignsAndTransactionTypesInAnAppleCardExport() throws {
        let url = try writeCSV("""
            Amount (USD),Type,Clearing Date,Description,Merchant,Category,Transaction Date,Purchased By
            42.50,Purchase,2026-04-15,Corner Market,Corner Market,Groceries,2026-04-14,Sample Person
            -12.50,Credit,2026-04-15,Corner Market return,Corner Market,Groceries,2026-04-14,Sample Person
            -200.00,Payment,2026-04-17,ACH deposit internet transfer,ACH,Payment,2026-04-17,Sample Person
            9.25,,2026-04-20,Bookshop,Bookshop,Shopping,2026-04-19,Sample Person
            -3.25,,2026-04-21,Unlabeled transaction,Unknown,,2026-04-21,Sample Person
            -1.06,Credit,2026-04-22,Daily Cash Adjustment,Apple,,2026-04-22,Sample Person
            -5.00,Purchase,2026-04-23,Conflicting sign,Market,Groceries,2026-04-23,Sample Person
            """)
        defer { try? FileManager.default.removeItem(at: url) }

        let rows = try readyRows(.read(url, id: 1))
        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.refund), .transfer, .ready(.purchase),
            .needsClassification, .excludedAtSource, .needsClassification
        ])
        #expect(rows[0].merchant == "Corner Market")
        #expect(rows[0].amount == Decimal(string: "42.50"))
        #expect(rows[1].amount == Decimal(string: "-12.50"))
        #expect(rows[5].isAdjustment)
        #expect(rows.filter(\.canApplyPurchaseSign).isEmpty)
    }

    @Test func similarGenericExportKeepsPerFileAmountReview() throws {
        let url = try writeCSV("""
            Transaction Date,Clearing Date,Description,Merchant,Category,Type,Amount
            2026-04-14,2026-04-15,Corner Market,Corner Market,Groceries,,42.50
            2026-04-17,2026-04-17,ACH deposit internet transfer,ACH,Payment,Payment,-200.00
            """)
        defer { try? FileManager.default.removeItem(at: url) }

        let rows = try readyRows(.read(url, id: 1))
        #expect(rows.map(\.disposition) == [.needsClassification, .needsClassification])
        #expect(rows[0].canApplyPurchaseSign)
        #expect(!rows[1].canApplyPurchaseSign)
    }

    @Test func ambiguousCSVDateRequiresASelection() throws {
        let url = try writeCSV("""
            Date,Payee,Debit Amount,Credit Amount
            4/5/2026,Market,12.50,
            4/6/2026,Deposit,,20.00
            """)
        defer { try? FileManager.default.removeItem(at: url) }

        let initial = StatementHistoryImportFile.read(url, id: 3)
        guard case .needsDateOrder = initial.result else {
            Issue.record("Expected ambiguous dates to ask for the CSV date order.")
            return
        }

        let monthFirst = try readyRows(.read(url, id: 3, dateOrder: .monthDayYear))
        let dayFirst = try readyRows(.read(url, id: 3, dateOrder: .dayMonthYear))
        let calendar = Calendar(identifier: .gregorian)
        #expect(calendar.component(.month, from: try #require(monthFirst.first?.date)) == 4)
        #expect(calendar.component(.month, from: try #require(dayFirst.first?.date)) == 5)
        #expect(monthFirst[0].amount == Decimal(string: "-12.50"))
        #expect(monthFirst[0].disposition == .ready(.purchase))
        #expect(monthFirst[1].disposition == .needsClassification)
        #expect(!monthFirst[1].canApplyPurchaseSign)
    }

    @Test func flagsInvalidDateAmountAndMalformedRecordWithoutLosingOtherRows() throws {
        let url = try writeCSV("""
            Date,Details,Amount
            2026-02-30,Market,10.00
            2026-02-20,Market,10.00blah
            2026-02-20,Market,10.00,Extra
            2026-02-20,Corner Store,-20.00
            """)
        defer { try? FileManager.default.removeItem(at: url) }

        let rows = try readyRows(.read(url, id: 1))
        #expect(rows.map(\.validationIssue) == [.invalidDate, .invalidAmount, .malformedRecord, nil])
        #expect(rows.last?.canApplyPurchaseSign == true)
    }

    @Test func accountNameAloneDoesNotSatisfyTheTransactionDescriptionColumn() throws {
        let url = try writeCSV("""
            Date,Account Name,Amount
            2026-01-04,Checking,1000.00
            """)
        defer { try? FileManager.default.removeItem(at: url) }

        guard case .failed = StatementHistoryImportFile.read(url, id: 1).result else {
            Issue.record("Expected a file error for a missing description column.")
            return
        }
    }

    @Test func statementPDFReviewShowsOpeningBalancesAndReadsUngroupedThousands() throws {
        let lines = ["01/05/2026 Opening Balance 1234.56", "01/06/2026 MARKET 1000.00"]
        let statement = try StatementPDFImportParser.parse(lines: lines, forHistoryReview: true)
        #expect(statement.rows.map { $0[1] } == ["Opening Balance", "MARKET"])
        #expect(statement.rows.map { $0[2] } == ["1234.56", "1000.00"])

        let standalone = try StatementPDFImportParser.parse(lines: lines)
        #expect(standalone.rows.count == 1)
        #expect(standalone.rows.first?[2] == "1000.00")
    }

    @Test func statementPDFReviewRejectsPaystubText() {
        #expect(throws: StatementPDFImportParserError.paystub) {
            try StatementPDFImportParser.parse(lines: [
                "Employee Earnings Statement", "Net Pay: $1000.00", "01/06/2026 Paycheck $1000.00"
            ], forHistoryReview: true)
        }
    }

    private func readyRows(_ file: StatementHistoryImportFile) throws -> [StatementHistoryImportFile.Row] {
        let rows: [StatementHistoryImportFile.Row]?
        if case .ready(let parsed) = file.result {
            rows = parsed
        } else {
            rows = nil
        }
        return try #require(rows)
    }

    private func writeCSV(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).csv")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
