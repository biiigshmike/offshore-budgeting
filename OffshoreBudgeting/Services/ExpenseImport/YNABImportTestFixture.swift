#if DEBUG
import Foundation

nonisolated enum YNABImportTestFixture {
    static let fileName = "YNAB Sample Register.csv"
    static let fullExportFileName = "YNAB Sample Full Export.zip"

    static let contents = """
    Account,Flag,Date,Payee,Category Group/Category,Category Group,Category,Memo,Outflow,Inflow,Cleared
    Apple Card,,2026-11-24,Northline Market,Essentials: Groceries,Essentials,Groceries,"Weekly shop, including pantry stock",$80.00,$0.00,Cleared
    Apple Card,,2026-11-24,Northline Market,Essentials: Groceries,Essentials,Groceries,Returned a purchase,$0.00,$30.00,Cleared
    Travel Visa,,2026-11-25,Weekend Market,Essentials: Groceries,Essentials,Groceries,Split (1/2) Groceries,$20.00,$0.00,Cleared
    Travel Visa,,2026-11-25,Weekend Market,Home: Household,Home,Household,Split (2/2) Household supplies,$40.00,$0.00,Cleared
    Checking,,2026-11-26,Studio Deposit,Inflow: Ready to Assign,Inflow,Ready to Assign,Confirm this deposit as income,$0.00,$1000.00,Cleared
    Checking,,2026-11-27,Payment: Apple Card,,,,Card payment,$50.00,$0.00,Cleared
    Apple Card,,2026-11-27,Payment: Checking,,,,Card payment,$0.00,$50.00,Cleared
    Checking,,2026-11-23,Starting Balance,Inflow: Ready to Assign,Inflow,Ready to Assign,Opening balance,$0.00,$500.00,Reconciled
    """ + "\n"

    static func fileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func fullExportFileURL() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fullExportFileName)
        try fullExportArchive().write(to: url, options: .atomic)
        return url
    }

    static func fullExportArchive() -> Data {
        let register = contents.replacingOccurrences(of: "2026-11-", with: "2022-08-") + """
        Checking,,2022-06-15,Cloud Storage,Services: Cloud Storage,Services,Cloud Storage,Monthly storage,$20.00,$0.00,Cleared
        Checking,,2022-07-15,Cloud Storage,Services: Cloud Storage,Services,Cloud Storage,Monthly storage,$20.00,$0.00,Cleared
        Checking,,2022-08-15,Cloud Storage,Services: Cloud Storage,Services,Cloud Storage,Monthly storage,$20.00,$0.00,Cleared
        """ + "\n"

        let plan = """
        Month,Category Group/Category,Category Group,Category,Assigned,Activity,Available
        Jun 2022,Services: Cloud Storage,Services,Cloud Storage,$0.00,-$20.00,-$20.00
        Jul 2022,Services: Cloud Storage,Services,Cloud Storage,$0.00,-$20.00,-$40.00
        Aug 2022,Essentials: Groceries,Essentials,Groceries,$150.00,-$70.00,$100.00
        Aug 2022,Home: Household,Home,Household,$60.00,-$40.00,$20.00
        Aug 2022,Services: Cloud Storage,Services,Cloud Storage,$0.00,-$20.00,-$60.00
        Sep 2022,Essentials: Groceries,Essentials,Groceries,$160.00,$0.00,$260.00
        Sep 2022,Home: Household,Home,Household,$0.00,$0.00,$20.00
        """ + "\n"

        return storedZIP(files: [("Offshore Sample Register.csv", register), ("Offshore Sample Plan.csv", plan)])
    }

    static func storedZIP(files: [(name: String, contents: String)]) -> Data {
        var archive = Data()
        var directory = Data()
        for file in files {
            let name = Data(file.name.utf8)
            let contents = Data(file.contents.utf8)
            let offset = UInt32(archive.count)
            let size = UInt32(contents.count)
            let checksum = YNABZIPArchive.checksum(contents)
            let nameLength = UInt32(name.count)
            let commonFields: [(UInt32, Int)] = [
                (20, 2), (0x0800, 2), (0, 2), // Version, UTF-8 flag, stored compression
                (0, 2), (0, 2), // Modified time and date
                (checksum, 4), (size, 4), (size, 4),
                (nameLength, 2), (0, 2) // Filename and extra field lengths
            ]

            append(fields: [(0x04034B50, 4)] + commonFields, to: &archive)
            archive.append(name)
            archive.append(contents)

            append(fields: [(0x02014B50, 4), (20, 2)] + commonFields, to: &directory)
            append(fields: [(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)], to: &directory)
            directory.append(name)
        }

        let directoryOffset = UInt32(archive.count)
        let entryCount = UInt32(files.count)
        archive.append(directory)
        append(fields: [
            (0x06054B50, 4), (0, 2), (0, 2),
            (entryCount, 2), (entryCount, 2),
            (UInt32(directory.count), 4), (directoryOffset, 4), (0, 2)
        ], to: &archive)
        return archive
    }

    private static func append(fields: [(value: UInt32, byteCount: Int)], to data: inout Data) {
        for field in fields {
            for index in 0..<field.byteCount {
                data.append(UInt8(truncatingIfNeeded: field.value >> (8 * index)))
            }
        }
    }
}
#endif
