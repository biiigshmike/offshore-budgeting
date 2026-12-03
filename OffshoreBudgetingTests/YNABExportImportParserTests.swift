import Foundation
import Testing
@testable import Offshore

#if DEBUG
struct YNABExportImportParserTests {
    private let register = """
    Account,Date,Payee,Inflow,Outflow
    Checking,2022-08-21,Cafe,$0.00,$12.00
    """
    private let plan = """
    Month,Category Group/Category,Assigned,Activity,Available
    Aug 2022,Home: Utilities,$25.00,-$20.00,$5.00
    """

    @Test func readsFullScreenshotArchiveAndRetainsSeparateHistoryAndPlanMonths() throws {
        try withFile(YNABImportTestFixture.fullExportArchive(), named: "example.zip") { url in
            let files = try YNABExportImportParser.parse(urls: [url])
            #expect(files.registerFileName == "Offshore Sample Register.csv")
            #expect(files.planFileName == "Offshore Sample Plan.csv")
            #expect(files.transactions.count == 11)
            #expect(files.transactions.filter { $0.disposition == .ready(.purchase) }.count == 6)
            #expect(files.transactions.filter(\.isSplitComponent).count == 2)
            #expect(files.transactions.filter { $0.disposition == .needsClassification }.count == 1)
            #expect(files.transactions.filter { !$0.disposition.allowsImport }.count == 3)

            let calendar = Calendar(identifier: .gregorian)
            let months = Set(files.planRows.compactMap(\.month).map { calendar.component(.month, from: $0) })
            #expect(months == [6, 7, 8, 9])
            #expect(files.planRows.compactMap(\.assigned).filter { $0 > 0 }.count == 3)
            #expect(files.planRows.allSatisfy { $0.validationIssue == nil })
            #expect(files.transactions.filter { $0.merchant == "Cloud Storage" }.map(\.amount) == [-20, -20, -20])
        }
    }

    @Test func routesLooseInputsByHeadersRatherThanFilename() throws {
        try withFile(Data(register.utf8), named: "Plan.csv") { registerURL in
            try withFile(Data(plan.utf8), named: "Register.csv") { planURL in
                let files = try YNABExportImportParser.parse(urls: [planURL, registerURL])
                #expect(files.registerFileName == "Plan.csv")
                #expect(files.planFileName == "Register.csv")
                #expect(files.transactions.first?.amount == -12)
                #expect(files.planRows.first?.assigned == 25)

                let planOnly = try YNABExportImportParser.parse(urls: [planURL])
                #expect(planOnly.planRows.count == 1)
                #expect(planOnly.transactions.isEmpty)
            }
        }
    }

    @Test func skipsUnrelatedArchiveEntriesAndRejectsDuplicateRegister() throws {
        let filtered = YNABImportTestFixture.storedZIP(files: [
            ("__MACOSX/duplicate.csv", register),
            ("export/._Register.csv", register),
            ("export/Savings.csv", "Date,Balance\n2022-08-28,1000"),
            ("export/misnamed Plan.csv", register)
        ])
        try withFile(filtered, named: "export.zip") { url in
            let files = try YNABExportImportParser.parse(urls: [url])
            #expect(files.registerFileName == "misnamed Plan.csv")
            #expect(files.transactions.count == 1)
        }
        let duplicate = YNABImportTestFixture.storedZIP(files: [("one.csv", register), ("two.tsv", register)])
        try withFile(duplicate, named: "export.zip") { url in
            #expect(throws: YNABExportImportParser.ParseError.multipleRegisters) {
                try YNABExportImportParser.parse(urls: [url])
            }
        }
    }

    @Test func readsDeflateCompressedZIP() throws {
        // A ZIP_DEFLATED archive containing the same synthetic plan as above.
        let base64 = """
        UEsDBBQAAAAIAIOkgl3w7ZFSXgAAAGgAAAAIAAAAcGxhbi5jc3bzzc8rydBxTixJTc8vqlRwL8ovLdCHcXUci4sz0/NSU3Qck0syyzJLgCJliZk5iUk5qVyOpekKRgZGRjoe+bmpVgqhJZk5mSWZqcU6KkamegYGOroqRgYgWgXE4wIAUEsBAhQDFAAAAAgAg6SCXfDtkVJeAAAAaAAAAAgAAAAAAAAAAAAAAIABAAAAAHBsYW4uY3N2UEsFBgAAAAABAAEANgAAAIQAAAAAAA==
        """
        let archive = try #require(Data(base64Encoded: base64))
        try withFile(archive, named: "export.zip") { url in
            let files = try YNABExportImportParser.parse(urls: [url])
            #expect(files.planRows.first?.available == 5)
        }
    }

    @Test func rejectsUnsafePathsAndOverstatedExpansionBeforeExtraction() throws {
        let unsafePath = YNABImportTestFixture.storedZIP(files: [("../Register.csv", register)])
        #expect(throws: YNABZIPArchive.ArchiveError.invalidArchive) {
            try YNABZIPArchive.delimitedFiles(in: unsafePath)
        }

        var large = YNABImportTestFixture.storedZIP(files: [("Register.csv", register)])
        let signature = try #require(large.range(of: Data([0x50, 0x4B, 0x01, 0x02])))
        let expandedSize = signature.lowerBound + 24
        large.replaceSubrange(expandedSize..<(expandedSize + 4), with: [0, 0, 0, 5])
        #expect(throws: YNABZIPArchive.ArchiveError.tooLarge) {
            try YNABZIPArchive.delimitedFiles(in: large)
        }

        let truncated = Data(large.dropLast(14))
        #expect(throws: YNABZIPArchive.ArchiveError.invalidArchive) {
            try YNABZIPArchive.delimitedFiles(in: truncated)
        }
    }

    @Test func keepsDateOrderPromptForRegistersInsideArchive() throws {
        let ambiguous = register.replacingOccurrences(of: "2022-08-21", with: "04/05/2022")
        let archive = YNABImportTestFixture.storedZIP(files: [("Register.csv", ambiguous), ("Plan.csv", plan)])
        try withFile(archive, named: "export.zip") { url in
            #expect(throws: YNABRegisterImportParser.ParseError.ambiguousDateOrder) {
                try YNABExportImportParser.parse(urls: [url])
            }
            let files = try YNABExportImportParser.parse(urls: [url], dateOrder: .dayMonthYear)
            let date = try #require(files.transactions.first?.date)
            #expect(Calendar(identifier: .gregorian).component(.month, from: date) == 5)
            #expect(files.planRows.count == 1)
        }
    }

    private func withFile(_ contents: Data, named name: String, check: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: name)
        try contents.write(to: url, options: .atomic)
        try check(url)
    }
}
#endif
