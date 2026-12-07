#if DEBUG
import Foundation

nonisolated enum CopilotImportTestFixture {
    static let fileName = "Copilot Money Sample.csv"

    static let contents = """
    date,name,amount,status,category,parent category,excluded,tags,type,account,account mask,note,recurring
    2022-06-15,Cloud Storage,20.00,posted,Cloud Storage,Services,false,Subscription,regular,Travel Visa,0812,Monthly storage,Cloud Storage
    2022-07-15,Cloud Storage,20.00,posted,Cloud Storage,Services,false,Subscription,regular,Travel Visa,0812,Monthly storage,Cloud Storage
    2022-08-15,Cloud Storage,20.00,posted,Cloud Storage,Services,false,Subscription,regular,Travel Visa,0812,Monthly storage,Cloud Storage
    2022-08-24,Northline Market,80.00,posted,Groceries,Essentials,false,Household,regular,Apple Card,0420,"Weekly shop, including pantry stock",
    2022-08-25,Northline Market,-30.00,posted,Groceries,Essentials,false,Household,regular,Apple Card,0420,Returned a purchase,
    2022-08-26,Studio Payroll,-1000.00,posted,,,false,,income,Checking,0051,Payday,
    2022-08-26,ACH Credit,-45.00,posted,,,false,,other,Checking,0051,Confirm the transaction type,
    2022-08-27,Northline Market,14.00,pending,Groceries,Essentials,false,,regular,Apple Card,0420,Still pending,
    2022-08-27,Office Supply,32.00,posted,Office,Work,true,,regular,Apple Card,0420,Excluded in Copilot Money,
    2022-08-28,Payment to Apple Card,50.00,posted,,,false,,internal transfer,Checking,0051,Card payment,
    2022-08-28,Payment from Checking,-50.00,posted,,,false,,internal transfer,Apple Card,0420,Card payment,
    """ + "\n"

    static func fileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
#endif
