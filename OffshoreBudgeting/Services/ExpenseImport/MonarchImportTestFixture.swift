#if DEBUG
import Foundation

enum MonarchImportTestFixture {
    static func fileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Monarch transaction history.csv")
        let contents = """
        Date,Merchant,Category,Account,Original Statement,Notes,Amount,Tags,Id
        2026-08-03,Sample Market,Groceries,Everyday Visa,SAMPLE MARKET,,-80.00,,test-purchase
        2026-08-04,Sample Market,Groceries,Everyday Visa,SAMPLE MARKET,,30.00,Refund,test-refund
        2026-08-05,Sample Payroll,Paycheck,Checking,SAMPLE PAYROLL,,1000.00,,test-income
        2026-08-06,Card Payment,Credit Card Payment,Checking,CARD PAYMENT,,-50.00,,test-payment-debit
        2026-08-06,Card Payment,Credit Card Payment,Everyday Visa,CARD PAYMENT,,50.00,,test-payment-credit
        """
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
#endif
