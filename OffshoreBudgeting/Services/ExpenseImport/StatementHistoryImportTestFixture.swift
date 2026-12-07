#if DEBUG
import CoreGraphics
import CoreText
import Foundation

nonisolated enum StatementHistoryImportTestFixture {
    static func fileURLs() throws -> [URL] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("StatementImportUITests")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let csv = directory.appendingPathComponent("Test Card Export.csv")
        try """
        Date,Description,Amount,Account,Category,Type
        2025-11-10,Test Market,32.50,Test Card,Test Groceries,Purchase
        2025-11-12,Test Market Refund,5.00,Test Card,Test Groceries,Refund
        """.write(to: csv, atomically: true, encoding: .utf8)

        let pdf = directory.appendingPathComponent("Test November Statement.pdf")
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(pdf as CFURL, mediaBox: &page, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.beginPDFPage(nil)
        let font = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        for (index, text) in [
            "For the period 11/01/2025 to 11/30/2025",
            "11/17/2025 COFFEE SHOP 12.50"
        ].enumerated() {
            let line = NSAttributedString(
                string: text,
                attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
            )
            context.textPosition = CGPoint(x: 48, y: 740 - CGFloat(index) * 20)
            CTLineDraw(CTLineCreateWithAttributedString(line), context)
        }
        context.endPDFPage()
        context.closePDF()

        let broken = directory.appendingPathComponent("Unreadable Statement.pdf")
        try Data("This is not a PDF.".utf8).write(to: broken, options: .atomic)
        return [csv, pdf, broken]
    }
}
#endif
