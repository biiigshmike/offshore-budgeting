import Foundation
import Testing
@testable import Offshore

struct YNABPlanImportParserTests {
    @Test func readsBudgetedAliasAndSignedTSVAmounts() throws {
        let contents = """
        Month\tCategory Group/Category\tBudgeted\tActivity\tAvailable
        Aug 2022\tHome: Utilities\t€25,00\t-€20,00\t€5,00
        2022-09\tHome: Utilities\t€0,00\t€−3,00\t(€1.005,00)
        """
        let rows = try YNABPlanImportParser.parse(contents: contents)
        #expect(rows.map(\.validationIssue) == [nil, nil])
        #expect(rows.map(\.categoryGroup) == ["Home", "Home"])
        #expect(rows.map(\.category) == ["Utilities", "Utilities"])
        #expect(rows.map(\.assigned) == [25, 0])
        #expect(rows.map(\.activity) == [-20, -3])
        #expect(rows.map(\.available) == [5, -1_005])
        let month = try #require(rows[0].month)
        let components = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: month)
        #expect(components.year == 2022 && components.month == 8 && components.day == 1)
    }

    @Test func retainsInvalidPlanRowsForReview() throws {
        let rows = try YNABPlanImportParser.parse(contents: """
        Month,Category Group,Category,Assigned,Activity,Available
        Aug 2022,Home,Utilities,$25.00,-$20.00,$5.00
        bogus,Home,Utilities,$25.00,-$20.00,$5.00
        Aug 2022,Home,,$25.00,-$20.00,$5.00
        Aug 2022,Home,Utilities,,$0.00,$0.00
        Aug 2022,Home,Utilities,$25.00,nope,$0.00
        Aug 2022,Home,Utilities,$25.00,$0.00,
        Aug 2022,Home,Utilities,$25.00,$0.00,$0.00,unexpected
        """)
        #expect(rows.map(\.validationIssue) == [
            nil, .invalidMonth, .missingCategory, .invalidAssigned, .invalidActivity, .invalidAvailable, .malformedRecord
        ])
    }

    @Test func requiresUniquePlanHeadersRatherThanReadingRegisters() throws {
        #expect(throws: YNABPlanImportParser.ParseError.missingPlanColumns) {
            try YNABPlanImportParser.parse(contents: "Account,Date,Payee,Inflow,Outflow")
        }
        #expect(throws: YNABPlanImportParser.ParseError.duplicatePlanColumn) {
            try YNABPlanImportParser.parse(contents: "Month,Category,Assigned,Budgeted,Activity,Available")
        }
        #expect(throws: YNABPlanImportParser.ParseError.noPlanRows) {
            try YNABPlanImportParser.parse(contents: "Month,Category,Assigned,Activity,Available")
        }
    }
}
