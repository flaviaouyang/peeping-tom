import Foundation
import zlib

/// A web response in the cache of a Chromium app, which keeps each in its own file: a header, the key (which ends in
/// the address), the body, a record about the body, the HTTP headers, sometimes a hash of the key, and a record about
/// the headers. The format is Chromium's own (`net/disk_cache/simple/simple_entry_format.h`) and may change.
struct ChromiumCacheEntry {
    /// The size of the file's header.
    static let headerSize = 24
    private static let recordSize = 24
    private static let keyHashSize = 32
    private static let maxKeyLength = 8_192

    /// The HTTP status, such as 200.
    let status: Int
    /// The HTTP headers, by lowercase name.
    let headers: [String: String]
    /// The body, still compressed.
    let body: Data

    /// Reads the length of the key from the start of a file.
    ///
    /// - Parameter header: The file's first `headerSize` bytes, or more.
    /// - Returns: The key's length, or nil when this isn't a cache file or its key is implausibly long.
    static func keyLength(header: Data) -> Int? {
        guard header.count >= headerSize, header.integer(at: 0, as: UInt64.self) == 0xfcfb_6d1b_a772_5c30
        else { return nil }
        let length = Int(header.integer(at: 12, as: UInt32.self))
        return length <= maxKeyLength ? length : nil
    }

    /// Reads a whole file.
    ///
    /// - Parameter file: The file's contents.
    /// - Returns: nil when the file is cut short, corrupt or laid out in another way.
    init?(file: Data) {
        guard let keyLength = Self.keyLength(header: file),
            let headersRecord = Record(file, at: file.count - Self.recordSize)
        else { return nil }
        let headersEnd = file.count - Self.recordSize - (headersRecord.followsKeyHash ? Self.keyHashSize : 0)
        let headersStart = headersEnd - headersRecord.size
        let bodyStart = Self.headerSize + keyLength
        let bodyEnd = headersStart - Self.recordSize
        guard bodyStart <= bodyEnd, let bodyRecord = Record(file, at: bodyEnd) else { return nil }
        let body = file.subdata(in: bodyStart..<bodyEnd)
        let headers = file.subdata(in: headersStart..<headersEnd)
        guard bodyRecord.matches(body), headersRecord.matches(headers),
            let (status, fields) = Self.http(headers)
        else { return nil }
        self.status = status
        self.headers = fields
        self.body = body
    }

    /// Finds the HTTP headers among the other facts kept with them: lines that end in a zero byte, then an empty line.
    private static func http(_ data: Data) -> (status: Int, fields: [String: String])? {
        guard let start = data.range(of: Data("HTTP/".utf8))?.lowerBound,
            let end = data.range(of: Data([0, 0]), in: start..<data.endIndex)?.lowerBound
        else { return nil }
        let lines = data[start..<end].split(separator: 0).map { String(decoding: $0, as: UTF8.self) }
        let statusLine = lines[0].split(separator: " ")
        guard statusLine.count > 1, let status = Int(statusLine[1]) else { return nil }
        let fields = lines.dropFirst().compactMap { line -> (String, String)? in
            guard let colon = line.firstIndex(of: ":") else { return nil }
            return (line[..<colon].lowercased(), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        return (status, Dictionary(fields, uniquingKeysWith: { first, _ in first }))
    }

    /// What the file says about the body or the headers just before it.
    private struct Record {
        let flags: UInt32
        let checksum: UInt32
        let size: Int

        var followsKeyHash: Bool { flags & 2 != 0 }

        init?(_ file: Data, at offset: Int) {
            guard offset >= 0, offset + recordSize <= file.count,
                file.integer(at: offset, as: UInt64.self) == 0xf4fa_6f45_970d_41d8
            else { return nil }
            flags = file.integer(at: offset + 8, as: UInt32.self)
            checksum = file.integer(at: offset + 12, as: UInt32.self)
            size = Int(file.integer(at: offset + 16, as: UInt32.self))
        }

        /// Whether the data is what was written, as far as the file can say.
        func matches(_ data: Data) -> Bool {
            let hasChecksum = flags & 1 != 0
            return !hasChecksum || data.crc32 == checksum
        }
    }
}

extension Data {
    /// The CRC-32 checksum, as in zlib.
    var crc32: UInt32 {
        withUnsafeBytes { UInt32(crc32_z(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)) }
    }

    /// Reads a little-endian integer. The caller checks that it is within the data.
    fileprivate func integer<T: FixedWidthInteger>(at offset: Int, as type: T.Type) -> T {
        T(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: type) })
    }
}
