#if DEBUG
import Foundation

nonisolated enum RocketMoneyImportTestFixture {
    static let fileName = "Rocket Money Sample.csv"

    static let contents = """
    Date,Original Date,Account Type,Account Name,Account Number,Institution Name,Name,Custom Name,Amount,Description,Category,Note,Ignored From,Tax Deductible,Transaction Tags
    06/15/2022,06/14/2022,Credit Card,Visa,900000000812,Northline Credit,CLOUD STG,Cloud Storage,20.00,CLOUD STG,Subscriptions,,,false,
    07/15/2022,07/14/2022,Credit Card,Visa,900000000812,Northline Credit,CLOUD STG,Cloud Storage,20.00,CLOUD STG,Subscriptions,,,false,
    08/15/2022,08/14/2022,Credit Card,Visa,900000000812,Northline Credit,CLOUD STG,Cloud Storage,20.00,CLOUD STG,Subscriptions,,,false,
    08/24/2022,08/23/2022,Credit Card,Visa,900000000420,Northline Credit,NORTHLINE MKT,Northline Market,80.00,NORTHLINE MKT,Groceries,"Weekly shop, including pantry stock",,false,Household
    08/25/2022,08/25/2022,Credit Card,Visa,900000000420,Northline Credit,NORTHLINE MKT,Northline Market,-30.00,NORTHLINE MKT,Groceries,Returned a purchase,,false,Household
    08/26/2022,08/26/2022,Checking,Checking,900000000051,Bay Bank,Studio Payroll,,-1000.00,ACH STUDIO,Income,Payday,,false,
    08/26/2022,08/26/2022,Checking,Checking,900000000051,Bay Bank,ACH Credit,,-45.00,ACH CREDIT,,Confirm the transaction type,,false,
    08/28/2022,08/28/2022,Checking,Checking,900000000051,Bay Bank,Payment to Visa,,50.00,ONLINE TRANSFER,Internal Transfers,,,false,
    08/28/2022,08/28/2022,Credit Card,Visa,900000000420,Northline Credit,Payment from Checking,,-50.00,CARD PAYMENT,Credit Card Payment,,,false,
    08/29/2022,08/29/2022,Credit Card,Visa,900000000420,Northline Credit,Office Supply,,32.00,OFFICE SUPPLY,Office,,Budgets,false,
    08/30/2022,08/30/2022,Credit Card,Visa,900000000420,Northline Credit,Invalid Purchase,,14.00,INVALID,Groceries,,,false,,Extra field
    """ + "\n"

    static func fileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
#endif
