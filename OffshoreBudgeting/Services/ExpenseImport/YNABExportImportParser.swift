import Foundation

nonisolated struct YNABImportFiles: Sendable {
    let transactions: [HistoryImportRow]
    let planRows: [YNABPlanImportRow]
    let registerFileName: String?
    let planFileName: String?
}

nonisolated enum YNABExportImportParser {
    enum ParseError: LocalizedError, Equatable {
        case fileSelection
        case selectArchiveAlone
        case unrecognizedFile(String)
        case noSupportedFilesInArchive
        case multipleRegisters
        case multiplePlans
        case fileTooLarge(String)

        var errorDescription: String? {
            switch self {
            case .fileSelection:
                String(localized: "Choose one YNAB ZIP, or up to two register and plan files.")
            case .selectArchiveAlone:
                String(localized: "Choose the YNAB ZIP on its own, or select the extracted register and plan files.")
            case .unrecognizedFile(let file):
                String(localized: "“\(file)” does not have the columns of a YNAB register or plan.")
            case .noSupportedFilesInArchive:
                String(localized: "The ZIP contains no recognizable YNAB register or plan files.")
            case .multipleRegisters:
                String(localized: "The selection contains more than one YNAB register. Choose a single register.")
            case .multiplePlans:
                String(localized: "The selection contains more than one YNAB plan. Choose a single plan.")
            case .fileTooLarge(let file):
                String(localized: "“\(file)” is too large. Try an export with fewer transactions.")
            }
        }
    }

    static func parse(
        urls: [URL],
        dateOrder: YNABRegisterImportParser.DateOrder? = nil
    ) throws -> YNABImportFiles {
        guard (1...2).contains(urls.count) else { throw ParseError.fileSelection }

        var files: [YNABZIPArchive.File] = []
        var isArchive = false
        for url in urls {
            let bytes = try readFile(at: url)
            if url.pathExtension.lowercased() == "zip" || YNABZIPArchive.hasSignature(bytes) {
                guard urls.count == 1 else { throw ParseError.selectArchiveAlone }
                files = try YNABZIPArchive.delimitedFiles(in: bytes)
                isArchive = true
            } else {
                files.append(YNABZIPArchive.File(name: url.lastPathComponent, contents: bytes))
            }
        }

        var register: (name: String, export: YNABDelimitedExport)?
        var plan: (name: String, export: YNABDelimitedExport)?
        for file in files {
            let text = String(data: file.contents, encoding: .utf8) ?? String(data: file.contents, encoding: .isoLatin1)
            guard let text, let export = try? YNABDelimitedExport(contents: text), let kind = export.kind else {
                if isArchive { continue }
                throw ParseError.unrecognizedFile(file.name)
            }
            switch kind {
            case .register:
                guard register == nil else { throw ParseError.multipleRegisters }
                register = (file.name, export)
            case .plan:
                guard plan == nil else { throw ParseError.multiplePlans }
                plan = (file.name, export)
            }
        }

        guard register != nil || plan != nil else { throw ParseError.noSupportedFilesInArchive }
        return YNABImportFiles(
            transactions: try register.map { try YNABRegisterImportParser.parse(export: $0.export, dateOrder: dateOrder) } ?? [],
            planRows: try plan.map { try YNABPlanImportParser.parse(export: $0.export) } ?? [],
            registerFileName: register?.name,
            planFileName: plan?.name
        )
    }

    private static func readFile(at url: URL) throws -> Data {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer { if didStartAccessing { url.stopAccessingSecurityScopedResource() } }

        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let limit = YNABZIPArchive.maximumInputBytes
        var data = Data()
        while let chunk = try handle.read(upToCount: min(262_144, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else { throw ParseError.fileTooLarge(url.lastPathComponent) }
        }
        return data
    }
}
