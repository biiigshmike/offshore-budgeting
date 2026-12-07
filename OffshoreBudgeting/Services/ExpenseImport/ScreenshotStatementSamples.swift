#if DEBUG
import CoreGraphics
import CoreText
import Foundation

nonisolated enum ScreenshotStatementSamples {
    static let csvFilename = "Harbor Card Transactions.csv"
    static let pdfFilename = "Harbor Card April Statement.pdf"

    private static let csv = """
    Date,Description,Amount,Account,Category,Type,Notes
    2026-01-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase,
    2026-02-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase,
    2026-03-15,Harbor Internet,49.00,Harbor Card,Utilities,Purchase,
    2026-03-17,Lighthouse Market,67.42,Harbor Card,Groceries,Purchase,Weekly groceries
    2026-03-19,Lighthouse Market Refund,12.49,Harbor Card,Groceries,Refund,
    2026-03-22,Harbor Card Payment,150.00,Harbor Card,,Card Payment,
    2026-03-27,Bayview Studio Payroll,1850.00,Harbor Checking,,Income,
    """ + "\n"

    static func write(to directory: URL) throws -> [URL] {
        let csvURL = directory.appendingPathComponent(csvFilename)
        let pdfURL = directory.appendingPathComponent(pdfFilename)
        let statement = try makePDF()
        try csv.write(to: csvURL, atomically: true, encoding: .utf8)
        try statement.write(to: pdfURL, options: .atomic)
        return [csvURL, pdfURL]
    }

    private static func makePDF() throws -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.beginPDFPage(nil)
        let navy = CGColor(red: 0.08, green: 0.19, blue: 0.27, alpha: 1)
        let teal = CGColor(red: 0.05, green: 0.37, blue: 0.40, alpha: 1)
        let bold = CTFontCreateWithName("Helvetica-Bold" as CFString, 26, nil)
        let body = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
        let mono = CTFontCreateWithName("Menlo-Regular" as CFString, 12, nil)
        let inset: CGFloat = 54

        func draw(_ text: String, y: CGFloat, font: CTFont, color: CGColor = navy) {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ]
            let line = NSAttributedString(string: text, attributes: attributes)
            context.textPosition = CGPoint(x: inset, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(line), context)
        }

        context.setFillColor(teal)
        context.fill(CGRect(x: inset, y: 735, width: 42, height: 4))
        draw("Harbor Card", y: 698, font: bold)
        draw("April 2026 statement", y: 673, font: body, color: teal)
        draw("For the period 04/01/2026 to 04/30/2026", y: 645, font: body)
        draw("Fictional statement for Offshore Screenshots", y: 623, font: body)
        context.setFillColor(CGColor(red: 0.91, green: 0.95, blue: 0.95, alpha: 1))
        context.fill(CGRect(x: inset - 10, y: 550, width: 524, height: 32))
        draw("DATE         DESCRIPTION                       AMOUNT", y: 563, font: mono, color: teal)

        for (index, row) in [
            ("04/06/2026", "BAYVIEW BOOKSHOP", "22.80"),
            ("04/11/2026", "LIGHTHOUSE MARKET", "58.36"),
            ("04/15/2026", "HARBOR INTERNET", "49.00"),
            ("04/18/2026", "REFUND LIGHTHOUSE MARKET", "-8.75"),
            ("04/24/2026", "CREDIT CARD PAYMENT", "-150.00")
        ].enumerated() {
            let description = row.1.padding(toLength: 30, withPad: " ", startingAt: 0)
            let amountPadding = String(repeating: " ", count: 8 - row.2.count)
            draw("\(row.0)   \(description)\(amountPadding)\(row.2)", y: 526 - CGFloat(index) * 34, font: mono)
        }

        draw("Purchase amounts are positive. Refunds and payments are negative.", y: 334, font: body)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
#endif
