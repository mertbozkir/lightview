import Compression
import Foundation

public enum ZipError: Error, Equatable {
    case notAZip
    case unsupported(String)
    case corrupt(String)
    case tooLarge(String)
}

/// Reads entries of a ZIP file (the container of XLSX, DOCX, PPTX) from its central directory.
/// Stored and deflated entries only; ZIP64 and encrypted entries are rejected, and callers fall
/// back to Quick Look.
public struct ZipArchive: Sendable {
    public struct Entry: Sendable {
        let method: UInt16
        let compressedSize: Int
        public let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    /// Guards against ZIP bombs: no single part of a workbook is expected to unpack past this.
    public static let maxEntrySize = 1 << 30

    private let data: Data
    public let entries: [String: Entry]

    public init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: Data) throws {
        self.data = data
        entries = try Self.readCentralDirectory(data)
    }

    public func contains(_ path: String) -> Bool { entries[path] != nil }

    public func read(_ path: String) throws -> Data {
        guard let entry = entries[path] else { throw ZipError.corrupt("missing \(path)") }
        guard entry.uncompressedSize <= Self.maxEntrySize else { throw ZipError.tooLarge(path) }
        let header = entry.localHeaderOffset
        guard data.u32(at: header) == 0x0403_4B50 else { throw ZipError.corrupt("local header of \(path)") }
        let start = header + 30 + Int(data.u16(at: header + 26)) + Int(data.u16(at: header + 28))
        guard start + entry.compressedSize <= data.count else { throw ZipError.corrupt("bounds of \(path)") }
        let compressed = data[data.startIndex + start ..< data.startIndex + start + entry.compressedSize]

        switch entry.method {
        case 0:
            return Data(compressed)
        case 8:
            if entry.uncompressedSize == 0 { return Data() }
            var output = Data(count: entry.uncompressedSize)
            let written = output.withUnsafeMutableBytes { out in
                compressed.withUnsafeBytes { input in
                    compression_decode_buffer(
                        out.bindMemory(to: UInt8.self).baseAddress!, entry.uncompressedSize,
                        input.bindMemory(to: UInt8.self).baseAddress!, entry.compressedSize,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.uncompressedSize else { throw ZipError.corrupt("inflate \(path)") }
            return output
        default:
            throw ZipError.unsupported("compression method \(entry.method)")
        }
    }

    private static func readCentralDirectory(_ data: Data) throws -> [String: Entry] {
        // The end-of-central-directory record sits in the last 22 + up to 65,535 comment bytes.
        guard data.count >= 22 else { throw ZipError.notAZip }
        var eocd = -1
        var position = data.count - 22
        let lowest = max(0, data.count - 22 - 65_535)
        while position >= lowest {
            if data.u32(at: position) == 0x0605_4B50 { eocd = position; break }
            position -= 1
        }
        guard eocd >= 0 else { throw ZipError.notAZip }
        let count = Int(data.u16(at: eocd + 10))
        let directoryOffset = Int(data.u32(at: eocd + 16))
        guard count != 0xFFFF, directoryOffset != 0xFFFF_FFFF else { throw ZipError.unsupported("ZIP64") }

        var entries: [String: Entry] = [:]
        var offset = directoryOffset
        for _ in 0..<count {
            guard offset + 46 <= data.count, data.u32(at: offset) == 0x0201_4B50 else {
                throw ZipError.corrupt("central directory")
            }
            let flags = data.u16(at: offset + 8)
            let nameLength = Int(data.u16(at: offset + 28))
            let extraLength = Int(data.u16(at: offset + 30))
            let commentLength = Int(data.u16(at: offset + 32))
            guard offset + 46 + nameLength <= data.count else { throw ZipError.corrupt("entry name") }
            let nameStart = data.startIndex + offset + 46
            let name = String(decoding: data[nameStart ..< nameStart + nameLength], as: UTF8.self)
            if flags & 1 != 0 { throw ZipError.unsupported("encrypted entry") }
            entries[name] = Entry(
                method: data.u16(at: offset + 10),
                compressedSize: Int(data.u32(at: offset + 20)),
                uncompressedSize: Int(data.u32(at: offset + 24)),
                localHeaderOffset: Int(data.u32(at: offset + 42))
            )
            offset += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }
}

extension Data {
    fileprivate func u16(at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        let i = startIndex + offset
        return UInt16(self[i]) | UInt16(self[i + 1]) << 8
    }

    fileprivate func u32(at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        let i = startIndex + offset
        return UInt32(self[i]) | UInt32(self[i + 1]) << 8 | UInt32(self[i + 2]) << 16 | UInt32(self[i + 3]) << 24
    }
}
