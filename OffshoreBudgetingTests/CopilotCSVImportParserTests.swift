import Foundation
import Testing
@testable import Offshore

struct CopilotCSVImportParserTests {
    @Test func readsReorderedColumnsAndQuotedMultilineNotesFromFile() throws {
        let contents = "\u{FEFF}" + [
            "Account Mask,Notes,Account,Type,Excluded,Amount,Name,Date,Status,Category,Parent Category,Tags,Associated Recurrings",
            "0142,\"First line, with \"\"quotes\"\"",
            "Second line\",Everyday Card,Regular,FALSE,20.00,\"Cloud, Inc.\",2022-06-15,Posted,Storage,Services,Shared,Cloud Storage",
            "0850,,Everyday Card,income,false,-125.25,Employer,2022-06-16,posted,,,,"
        ].joined(separator: "\r\n")
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).csv")
        try contents.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let rows = try CopilotCSVImportParser.parse(url: url)

        #expect(rows.map(\.id) == [2, 3])
        #expect(rows.map(\.account) == ["Everyday Card", "Everyday Card"])
        #expect(rows.map(\.accountMask) == ["0142", "0850"])
        #expect(rows.map(\.disposition) == [.ready(.purchase), .ready(.income)])
        let purchase = try #require(rows.first)
        #expect(purchase.merchant == "Cloud, Inc.")
        #expect(purchase.notes == "First line, with \"quotes\"\r\nSecond line")
        #expect(purchase.tags == "Shared")
        #expect(purchase.category == "Storage")
        #expect(purchase.categoryGroup == "Services")
        #expect(purchase.recurringAssociation == "Cloud Storage")
        #expect(purchase.sourceStatus == "Posted")
        #expect(purchase.amount == Decimal(-20))
        #expect(purchase.amountText == "20.00")
        #expect(rows.last?.amount == Decimal(string: "125.25"))
        #expect(rows.allSatisfy { $0.sourceID == nil })
    }

    @Test func classifiesSignedPaymentsAndRetainsDistinctReasonsForSkippedRows() throws {
        let rows = try parse("""
        date,name,amount,status,category,excluded,type,account
        2022-08-20,Market,+80.50,posted,Groceries,false,regular,Card
        2022-08-21,Market,-30.20,posted,Groceries,false,regular,Card
        2022-08-22,Employer,-1000,posted,,false,income,Checking
        2022-08-22,Employer,40,posted,,false,income,Checking
        2022-08-22,Other,-45,posted,,false,,Checking
        2022-08-23,Market,6,pending,Groceries,false,regular,Card
        2022-08-23,Market,16,posted,Groceries,true,regular,Card
        2022-08-24,Payment,50,posted,,false,internal transfer,Checking
        2022-08-24,Payment,-50,posted,,false,INTERNAL_TRANSFER,Card
        """)

        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.refund), .ready(.income), .needsClassification,
            .needsClassification, .pending, .excludedAtSource, .transfer, .transfer
        ])
        #expect(rows.map(\.amount) == [
            Decimal(string: "-80.50"), Decimal(string: "30.20"), Decimal(1000), Decimal(-40),
            Decimal(45), Decimal(-6), Decimal(-16), Decimal(-50), Decimal(50)
        ])
        #expect(rows[1].category == "Groceries")
        #expect(rows[5].sourceStatus == "pending")
        #expect(rows.suffix(4).allSatisfy { !$0.disposition.allowsImport })
    }

    @Test func rejectsMalformedRowsAndUnknownSafetyFields() throws {
        let rows = try parse("""
        date,name,amount,status,excluded,type,account
        2022-02-29,Market,12.50,posted,false,regular,Card
        2022-08-20,Market,12.50 invalid,posted,false,regular,Card
        2022-08-20,Market,0.00,posted,false,regular,Card
        2022-08-20,Market,12.50,posted,false,regular,
        2022-08-20,,12.50,posted,false,regular,Card
        2022-08-20,Market,12.50,unknown,false,regular,Card
        2022-08-20,Market,12.50,posted,unknown,regular,Card
        2022-08-20,Market,12.50,posted,false,regular,Card,extra
        2022-08-20,Bad"Quote,12.50,posted,false,regular,Card
        2022-08-20,Market,12.50,posted,false,regular,Card
        """)

        #expect(rows.map(\.validationIssue) == [
            .invalidDate, .invalidAmount, .invalidAmount, .missingAccount, .missingMerchant,
            .invalidSourceStatus, .invalidExclusionMarker, .malformedRecord, .malformedRecord, nil
        ])
        #expect(rows.dropLast().allSatisfy { $0.disposition == .invalid })
        #expect(rows.last?.disposition == .ready(.purchase))
    }

    @Test func rejectsWrongHeadersDuplicateColumnsAndExportsWithoutValidRows() throws {
        #expect(throws: CopilotCSVImportParser.ParseError.missingTransactionColumns) {
            try parse("Date,Name,Amount,Account\n2022-08-20,Market,12.50,Card")
        }
        #expect(throws: CopilotCSVImportParser.ParseError.duplicateTransactionColumn) {
            try parse("date,name,amount,status,excluded,type,account,note,notes")
        }
        #expect(throws: CopilotCSVImportParser.ParseError.noUsableTransactions) {
            try parse("date,name,amount,status,excluded,type,account\n2022-08-20,Market,0,posted,false,regular,Card")
        }
    }

    @Test func screenshotsSampleHasSixReadyRowsAndThreeRecurringPayments() throws {
        let rows = try parse(CopilotImportTestFixture.contents)

        #expect(rows.map(\.disposition) == [
            .ready(.purchase), .ready(.purchase), .ready(.purchase), .ready(.purchase),
            .ready(.refund), .ready(.income), .needsClassification, .pending, .excludedAtSource,
            .transfer, .transfer
        ])
        #expect(rows.filter { $0.recurringAssociation == "Cloud Storage" }.map(\.amount) == [
            Decimal(-20), Decimal(-20), Decimal(-20)
        ])
        #expect(Set(rows.filter { $0.disposition.allowsImport }.map(\.account)) == ["Apple Card", "Checking", "Travel Visa"])
    }

    private func parse(_ contents: String) throws -> [HistoryImportRow] {
        try CopilotCSVImportParser.parse(csv: CSVParser.parse(contents: contents))
    }
}
