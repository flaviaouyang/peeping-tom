import Foundation

/// Reads Claude's limit resets from the usage response that Claude Desktop leaves in its cache, without a request or
/// a sign-in. Claude Desktop refreshes it only while its own usage page is open, so the resets keep their date.
///
/// The cache is private to Claude Desktop and may change: whatever can't be read is unknown, never 0.
public struct ClaudeResetsReader: Sendable {
    static let address = "/usage?cedar_ember=1"
    static let maxFileSize = 4 << 20
    static let maxBodySize = 2 << 20

    private let folder: URL

    /// Creates a reader of the installed Claude Desktop's cache.
    public init() {
        self.init(folder: .applicationSupportDirectory.appending(path: "Claude/Cache/Cache_Data"))
    }

    init(folder: URL) {
        self.folder = folder
    }

    /// Reads the resets as they were when Claude Desktop last asked for them.
    ///
    /// - Returns: The resets and their date, or nil when unknown.
    public func read() -> LimitResets? {
        guard let (file, modified) = newestFile(), let data = Self.contents(of: file),
            let entry = ChromiumCacheEntry(file: data), entry.status == 200,
            entry.headers["content-encoding"]?.lowercased() == "zstd",
            let body = ZstdDecoder.decompress(entry.body, limit: Self.maxBodySize),
            let usage = try? JSONDecoder().decode(Usage.self, from: body)
        else { return nil }
        let grants = usage.cedarEmber.grants
        guard grants.allSatisfy({ (0...1_000_000).contains($0.resetsLeft) }) else { return nil }
        return LimitResets(
            availableCount: grants.reduce(0) { $0 + $1.resetsLeft },
            resets: grants.map {
                LimitResets.Reset(
                    title: $0.label, status: nil, expiresAt: JSON.date($0.endsAt), clears: $0.clears,
                    usableNow: $0.usableNow, resetsLeft: $0.resetsLeft)
            },
            readAt: entry.headers["date"].flatMap(Self.httpDate) ?? modified)
    }

    /// Finds the newest usage response, since each account leaves its own.
    private func newestFile() -> (URL, modified: Date)? {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return files?.lazy
            .filter { $0.lastPathComponent.hasSuffix("_0") && Self.isUsage($0) }
            .compactMap { file in
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                return values?.contentModificationDate.map { (file, $0) }
            }
            .max { $0.1 < $1.1 }
    }

    /// Whether a file holds the usage response, reading no further than its address.
    private static func isUsage(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: ChromiumCacheEntry.headerSize),
            let length = ChromiumCacheEntry.keyLength(header: header),
            let key = try? handle.read(upToCount: length)
        else { return false }
        return key.range(of: Data(address.utf8)) != nil
    }

    private static func contents(of file: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxFileSize + 1), data.count <= maxFileSize else { return nil }
        return data
    }

    /// Reads an HTTP date, such as `Wed, 16 Dec 2026 15:00:00 GMT`.
    private static func httpDate(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: text)
    }

    /// The part of the response that holds the resets. A missing or changed count makes all of it unreadable.
    private struct Usage: Decodable {
        struct CedarEmber: Decodable {
            let grants: [Grant]
        }

        struct Grant: Decodable {
            let label: String?
            let resetsLeft: Int
            let endsAt: String?
            let clears: [String]?
            let usableNow: Bool?

            enum CodingKeys: String, CodingKey {
                case label, clears
                case resetsLeft = "resets_left"
                case endsAt = "ends_at"
                case usableNow = "usable_now"
            }
        }

        let cedarEmber: CedarEmber

        enum CodingKeys: String, CodingKey {
            case cedarEmber = "cedar_ember"
        }
    }
}
