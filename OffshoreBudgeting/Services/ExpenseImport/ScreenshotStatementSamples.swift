#if OFFSHORE_SCREENSHOTS
import CoreGraphics
import CoreText
import Foundation

nonisolated enum ScreenshotStatementSamples {
    static func write(to directory: URL) throws -> [URL] {
        let csv = directory.appendingPathComponent("Harbor Transactions.csv")
        let pdf = directory.appendingPathComponent("Harbor Card April Statement.pdf")
        try transactions.write(to: csv, atomically: true, encoding: .utf8)
        try statement().write(to: pdf, options: .atomic)
        return [csv, pdf]
    }

    private static let transactions = """
    Date,Description,Amount,Account,Category,Type
    2026-01-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase
    2026-02-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase
    2026-03-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase
    2026-03-17,Lighthouse Market,67.42,Harbor Card,Groceries,Purchase
    2026-03-19,Lighthouse Market Refund,12.49,Harbor Card,Groceries,Refund
    2026-03-20,Bus Pass,35.00,Harbor Card,Transport,Purchase
    2026-03-22,Harbor Card Payment,150.00,Harbor Card,,Card Payment
    2026-03-27,Bayview Studio Payroll,1850.00,Harbor Checking,,Income
    2026-03-30,Mobile Deposit,45.00,Harbor Checking,,
    """

    private static func statement() throws -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        let attributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        let lines = [
            "Harbor Card",
            "Monthly statement · April 2026",
            "Fictional sample for Offshore Screenshots",
            "",
            "04/01/2026 Opening Balance 122.45",
            "04/06/2026 Purchase Bayview Bookshop 22.80",
            "04/11/2026 Purchase Lighthouse Market 58.36",
            "04/15/2026 Purchase Harbor Internet 49.00",
            "04/18/2026 Refund Lighthouse Market -8.75",
            "04/24/2026 Credit Card Payment -150.00"
        ]
        context.beginPDFPage(nil)
        for (index, text) in lines.enumerated() {
            context.textPosition = CGPoint(x: 54, y: 730 - CGFloat(index) * 27)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            CTLineDraw(line, context)
        }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
#endif
