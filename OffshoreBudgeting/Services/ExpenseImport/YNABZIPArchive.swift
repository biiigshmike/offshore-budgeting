import Foundation
import zlib

nonisolated enum YNABZIPArchive {
    static let maximumInputBytes = 32 * 1_024 * 1_024
    private static let maximumExpandedBytes = 64 * 1_024 * 1_024
    private static let maximumEntries = 256

    struct File {
        let name: String
        let contents: Data
    }

    enum ArchiveError: LocalizedError, Equatable {
        case tooLarge
        case invalidArchive
        case unsupportedCompression
        case protectedFile

        var errorDescription: String? {
            switch self {
            case .tooLarge:
                String(localized: "This YNAB export is too large. Extract the files and choose the register and plan separately.")
            case .invalidArchive:
                String(localized: "This ZIP could not be read. Download a fresh YNAB export or extract its files and select them separately.")
            case .unsupportedCompression:
                String(localized: "This ZIP uses an unsupported compression format. Extract its files and select them separately.")
            case .protectedFile:
                String(localized: "This ZIP is protected. Extract its files and select them separately.")
            }
        }
    }

    static func hasSignature(_ data: Data) -> Bool {
        data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || data.starts(with: [0x50, 0x4B, 0x05, 0x06])
    }

    static func delimitedFiles(in data: Data) throws -> [File] {
        guard data.count <= maximumInputBytes else { throw ArchiveError.tooLarge }
        let bytes = Bytes(data: data)
        let directory = try readDirectory(in: bytes)
        var cursor = directory.range.lowerBound
        var remainingBytes = maximumExpandedBytes
        var files: [File] = []

        for _ in 0..<directory.count {
            guard cursor + 46 <= directory.range.upperBound, bytes.u32(cursor) == 0x02014B50 else {
                throw ArchiveError.invalidArchive
            }
            let nameLength = bytes.u16(cursor + 28)
            let end = cursor + 46 + nameLength + bytes.u16(cursor + 30) + bytes.u16(cursor + 32)
            guard nameLength > 0, end <= directory.range.upperBound, bytes.u16(cursor + 34) == 0 else {
                throw ArchiveError.invalidArchive
            }
            let nameData = bytes.slice((cursor + 46)..<(cursor + 46 + nameLength))
            let flags = bytes.u16(cursor + 8)
            guard let path = String(data: nameData, encoding: .utf8)
                ?? (flags & 0x0800 == 0 ? String(data: nameData, encoding: .isoLatin1) : nil) else {
                throw ArchiveError.invalidArchive
            }

            if let name = try delimitedFileName(in: path) {
                if flags & 0x2041 != 0 { throw ArchiveError.protectedFile }
                let entry = Entry(
                    flags: flags,
                    compression: bytes.u16(cursor + 10),
                    crc: UInt32(bytes.u32(cursor + 16)),
                    compressedSize: bytes.u32(cursor + 20),
                    expandedSize: bytes.u32(cursor + 24),
                    localOffset: bytes.u32(cursor + 42),
                    name: nameData
                )
                guard entry.expandedSize <= remainingBytes else { throw ArchiveError.tooLarge }
                remainingBytes -= entry.expandedSize
                let contents = try extract(entry, from: bytes, directoryOffset: directory.range.lowerBound)
                files.append(File(name: name, contents: contents))
            }
            cursor = end
        }
        guard cursor == directory.range.upperBound else { throw ArchiveError.invalidArchive }
        return files
    }

    private struct Directory {
        let range: Range<Int>
        let count: Int
    }

    private struct Entry {
        let flags: Int
        let compression: Int
        let crc: UInt32
        let compressedSize: Int
        let expandedSize: Int
        let localOffset: Int
        let name: Data
    }

    private struct Bytes {
        let data: Data
        var count: Int { data.count }

        private func byte(_ offset: Int) -> Int {
            Int(data[data.startIndex + offset])
        }

        func u16(_ offset: Int) -> Int {
            byte(offset) | (byte(offset + 1) << 8)
        }

        func u32(_ offset: Int) -> Int {
            u16(offset) | (u16(offset + 2) << 16)
        }

        func slice(_ range: Range<Int>) -> Data {
            data.subdata(in: (data.startIndex + range.lowerBound)..<(data.startIndex + range.upperBound))
        }
    }

    private static func readDirectory(in bytes: Bytes) throws -> Directory {
        let footerSize = 22
        guard bytes.count >= footerSize else { throw ArchiveError.invalidArchive }
        let first = max(0, bytes.count - footerSize - Int(UInt16.max))
        for offset in stride(from: bytes.count - footerSize, through: first, by: -1) {
            guard bytes.u32(offset) == 0x06054B50,
                  offset + footerSize + bytes.u16(offset + 20) == bytes.count else { continue }
            let count = bytes.u16(offset + 10)
            guard count <= maximumEntries else { throw ArchiveError.tooLarge }
            let size = bytes.u32(offset + 12)
            let start = bytes.u32(offset + 16)
            guard bytes.u16(offset + 4) == 0, bytes.u16(offset + 6) == 0,
                  bytes.u16(offset + 8) == count, start + size == offset else {
                throw ArchiveError.invalidArchive
            }
            return Directory(range: start..<offset, count: count)
        }
        throw ArchiveError.invalidArchive
    }

    private static func delimitedFileName(in path: String) throws -> String? {
        // Entries are opened in memory. Validate paths without using them as destinations.
        let normalized = path.replacingOccurrences(of: "\\", with: "/")
        let parts = normalized.split(separator: "/")
        guard !normalized.hasPrefix("/"), !normalized.contains("\0"), !parts.contains(".."),
              parts.first?.hasSuffix(":") != true else { throw ArchiveError.invalidArchive }
        guard !normalized.hasSuffix("/"), !parts.contains("__MACOSX"),
              let name = parts.last, !name.hasPrefix("._"),
              name.lowercased().hasSuffix(".csv") || name.lowercased().hasSuffix(".tsv") else { return nil }
        return String(name)
    }

    private static func extract(_ entry: Entry, from bytes: Bytes, directoryOffset: Int) throws -> Data {
        let offset = entry.localOffset
        guard offset + 30 <= directoryOffset, bytes.u32(offset) == 0x04034B50,
              bytes.u16(offset + 6) == entry.flags, bytes.u16(offset + 8) == entry.compression else {
            throw ArchiveError.invalidArchive
        }

        let nameEnd = offset + 30 + bytes.u16(offset + 26)
        let bodyStart = nameEnd + bytes.u16(offset + 28)
        let bodyEnd = bodyStart + entry.compressedSize
        guard bodyEnd <= directoryOffset, bytes.slice((offset + 30)..<nameEnd) == entry.name else {
            throw ArchiveError.invalidArchive
        }

        let compressed = bytes.slice(bodyStart..<bodyEnd)
        let contents: Data
        switch entry.compression {
        case 0:
            guard entry.compressedSize == entry.expandedSize else { throw ArchiveError.invalidArchive }
            contents = compressed
        case 8:
            contents = try inflateRaw(compressed, expectedSize: entry.expandedSize)
        default:
            throw ArchiveError.unsupportedCompression
        }
        guard checksum(contents) == entry.crc else { throw ArchiveError.invalidArchive }
        return contents
    }

    private static func inflateRaw(_ compressed: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ArchiveError.invalidArchive
        }
        defer { inflateEnd(&stream) }

        let outputLength = max(1, expectedSize)
        var output = Data(count: outputLength)
        let status = compressed.withUnsafeBytes { input in
            output.withUnsafeMutableBytes { destination in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(compressed.count)
                stream.next_out = destination.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(outputLength)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, stream.total_out == expectedSize,
              stream.total_in == compressed.count else { throw ArchiveError.invalidArchive }
        return expectedSize == 0 ? Data() : output
    }

    static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes {
            UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)))
        }
    }
}
