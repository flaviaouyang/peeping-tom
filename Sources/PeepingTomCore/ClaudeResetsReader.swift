import Foundation

/// Reads Claude's limit resets from the usage response that Claude Desktop leaves in its cache, without a request or
/// a sign-in. Claude Desktop refreshes it only while its own usage page is open, so the resets keep their date.
///
/// The cache is private to Claude Desktop and may change: whatever can't be read is unknown, never 0.
public struct ClaudeResetsReader: Sendable {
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
        newestFile().flatMap { file, modified in
            Self.contents(of: file).flatMap { Self.resets(file: $0, modified: modified) }
        }
    }

    /// Reads the resets from a cache file's contents. The file may have changed since it was chosen, so only the
    /// contents themselves say whether they are the usage response.
    ///
    /// - Parameters:
    ///   - file: The contents.
    ///   - modified: When the file was last changed, for a response without a date.
    /// - Returns: The resets, or nil when unknown.
    static func resets(file: Data, modified: Date) -> LimitResets? {
        guard let entry = ChromiumCacheEntry(file: file), isUsage(entry.url), entry.status == 200,
            entry.headers["content-encoding"]?.lowercased() == "zstd",
            let body = ZstdDecoder.decompress(entry.body, limit: maxBodySize),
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
            readAt: entry.headers["date"].flatMap(httpDate) ?? modified)
    }

    /// Whether an address is that of the usage response: on `claude.ai` or a subdomain of it, with a path that ends in
    /// `/usage`, asked with `cedar_ember=1`, among other parameters if any.
    static func isUsage(_ url: URL) -> Bool {
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let values = (parts?.queryItems ?? []).filter { $0.name == "cedar_ember" }.map(\.value)
        let host = url.host()?.lowercased() ?? ""
        return url.scheme == "https" && (host == "claude.ai" || host.hasSuffix(".claude.ai"))
            && url.path(percentEncoded: true).hasSuffix("/usage") && values == ["1"]
    }

    /// Finds the newest usage response, since each account leaves its own. The file stays open, so that what is read
    /// next is the file that was chosen, even when Claude Desktop puts another in its place.
    private func newestFile() -> (FileHandle, modified: Date)? {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        var newest: (FileHandle, modified: Date)?
        for file in files ?? [] where file.lastPathComponent.hasSuffix("_0") {
            guard let handle = try? FileHandle(forReadingFrom: file), Self.holdsUsage(handle),
                let modified = Self.modified(handle), modified > newest?.modified ?? .distantPast
            else { continue }
            newest = (handle, modified)
        }
        return newest
    }

    /// Whether a file holds the usage response, reading no further than its address.
    private static func holdsUsage(_ file: FileHandle) -> Bool {
        guard let header = try? file.read(upToCount: ChromiumCacheEntry.headerSize),
            let length = ChromiumCacheEntry.keyLength(header: header),
            let key = try? file.read(upToCount: length), let url = ChromiumCacheEntry.url(key: key)
        else { return false }
        return isUsage(url)
    }

    private static func modified(_ file: FileHandle) -> Date? {
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0 else { return nil }
        let time = info.st_mtimespec
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9)
    }

    /// Reads a whole file, or nil when it is too large.
    private static func contents(of file: FileHandle) -> Data? {
        guard (try? file.seek(toOffset: 0)) != nil, let data = try? file.read(upToCount: maxFileSize + 1),
            data.count <= maxFileSize
        else { return nil }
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
