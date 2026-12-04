import Foundation
import Testing
@testable import Offshore

struct RocketMoneyCSVImportParserTests {
    @Test func recognizesTheExportAndUsesDisplayedDateAndCustomName() throws {
        let rows = try RocketMoneyCSVImportParser.parse(csv: CSVParser.parse(contents: RocketMoneyImportTestFixture.contents))
        let first = try #require(rows.first)
        #expect(first.dateText == "06/15/2022" && first.merchant == "Cloud Storage" && first.amount == -20)
        let date = try #require(first.date)
        #expect(Calendar(identifier: .gregorian).component(.day, from: date) == 15)
        #expect(first.accountMask == "•••• 0812" && !first.accountTitle.contains("900000000812"))
        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.purchase), .ready(.purchase), .ready(.purchase), .ready(.refund),
            .ready(.income), .needsClassification, .transfer, .transfer, .excludedAtSource, .invalid
        ])
        #expect(rows.last?.validationIssue == .malformedRecord)
    }

    @Test func validatesHeaderAmountsAndCalendarDatesAndHonorsBothExclusions() throws {
        let unrelated = try CSVParser.parse(contents: "Date,Account,Name,Amount\n06/01/2022,Card,Store,20")
        #expect(throws: RocketMoneyCSVImportParser.ParseError.missingTransactionColumns) {
            try RocketMoneyCSVImportParser.parse(csv: unrelated)
        }
        let duplicate = try CSVParser.parse(contents: "Date,Account Name,Name,Amount,AMOUNT,Category,Ignored From")
        #expect(throws: RocketMoneyCSVImportParser.ParseError.duplicateTransactionColumn) {
            try RocketMoneyCSVImportParser.parse(csv: duplicate)
        }
        let contents = """
        Date,Account Name,Name,Amount,Category,Ignored From
        2024-02-29,Card,Store,"1,234.50",Shopping,false
        02/29/2023,Card,Store,20,Shopping,
        3/1/2024,Card,Store,20USD,Shopping,
        3/1/2024,Card,Store,20,Shopping,Budgets
        3/1/2024,Card,Store,20,Shopping,Everything
        3/1/2024,Card,Refund,-5,Refunds,
        3/1/2024,Card,Unmatched credit,-20,Shopping,
        """
        let rows = try RocketMoneyCSVImportParser.parse(csv: CSVParser.parse(contents: contents))
        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .invalid, .invalid, .excludedAtSource, .excludedAtSource, .ready(.refund), .needsClassification
        ])
        #expect(rows[0].amount == Decimal(string: "-1234.50"))
        #expect(rows[1].validationIssue == .invalidDate && rows[2].validationIssue == .invalidAmount)
    }
}
