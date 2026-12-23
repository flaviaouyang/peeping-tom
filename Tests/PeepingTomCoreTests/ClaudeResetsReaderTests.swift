import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ClaudeResetsReaderTests {
    private static let usage = "https://claude.ai/api/organizations/example/usage?cedar_ember=1"
    private static let grants = """
        {"cedar_ember":{"grants":[\
        {"label":"Example full","resets_left":2,"ends_at":"2026-12-25T23:59:00Z","clears":["one","two"],\
        "usable_now":true},\
        {"label":"Example part","resets_left":1,"ends_at":null,"clears":["two"],"usable_now":false}]}}
        """

    /// Writes cache files to a new folder, oldest first, and reads the resets from it.
    private func read(_ files: [Data]) throws -> LimitResets? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, file) in files.enumerated() {
            let url = folder.appending(path: "000000000000000\(index)_0")
            try file.write(to: url)
            let modified = Date(timeIntervalSince1970: 1_000 + Double(index))
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
        return ClaudeResetsReader(folder: folder).read()
    }

    private func entry(
        _ body: String, address: String = usage, status: Int = 200, encoding: String = "zstd",
        date: String? = "Wed, 16 Dec 2026 15:00:00 GMT"
    ) -> Data {
        entry(compressed: compress(Data(body.utf8)), address: address, status: status, encoding: encoding, date: date)
    }

    private func entry(
        compressed body: Data, address: String = usage, status: Int = 200, encoding: String = "zstd",
        date: String? = nil, hasKeyHash: Bool = true, version: UInt32 = 5
    ) -> Data {
        let key = Data("1/0/\(address)".utf8)
        let lines = ["HTTP/1.1 \(status)", date.map { "Date: \($0)" }, "content-encoding:\(encoding)"]
        let headers = Data([1, 2, 3, 4]) + Data((lines.compactMap { $0 }.joined(separator: "\0") + "\0\0").utf8)
        var file = little(UInt64(0xfcfb_6d1b_a772_5c30)) + little(version) + little(UInt32(key.count))
        file += Data(count: 8) + key
        file += body + record(body, flags: 1, size: 0)
        file += headers + Data(count: hasKeyHash ? 32 : 0)
        file += record(headers, flags: hasKeyHash ? 3 : 1, size: UInt32(headers.count))
        return file
    }

    private func record(_ data: Data, flags: UInt32, size: UInt32) -> Data {
        little(UInt64(0xf4fa_6f45_970d_41d8)) + little(flags) + little(data.crc32) + little(size) + Data(count: 4)
    }

    private func little(_ value: some FixedWidthInteger) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    @Test func grantsAreReadWithTheirDate() throws {
        #expect(
            try read([entry("{}", address: "https://claude.ai/other"), entry(Self.grants)])
                == LimitResets(
                    availableCount: 3,
                    resets: [
                        .init(
                            title: "Example full", status: nil, expiresAt: date("2026-12-25T23:59:00Z"),
                            clears: ["one", "two"], usableNow: true, resetsLeft: 2),
                        .init(
                            title: "Example part", status: nil, expiresAt: nil, clears: ["two"], usableNow: false,
                            resetsLeft: 1),
                    ],
                    readAt: date("2026-12-16T15:00:00Z")))
    }

    @Test func withoutAnHTTPDateTheFileGivesIt() throws {
        let resets = try read([entry(Self.grants, date: nil)])
        #expect(resets?.readAt == Date(timeIntervalSince1970: 1_000))
    }

    @Test func theKeyHashIsOptional() throws {
        let file = entry(compressed: compress(Data(Self.grants.utf8)), hasKeyHash: false)
        #expect(try read([file])?.availableCount == 3)
    }

    @Test func theNewestResponseCounts() throws {
        let none = entry(#"{"cedar_ember":{"grants":[]}}"#)
        #expect(try read([entry(Self.grants), none])?.availableCount == 0)
        #expect(try read([none, entry(Self.grants)])?.availableCount == 3)
        #expect(try read([entry(Self.grants), entry("not JSON")]) == nil)
    }

    @Test(arguments: [
        "", "not JSON", "[]", "{}", #"{"cedar_ember":null}"#, #"{"cedar_ember":{}}"#,
        #"{"cedar_ember":{"grants":null}}"#, #"{"cedar_ember":{"grants":{}}}"#,
        #"{"cedar_ember":{"grants":["example"]}}"#, #"{"cedar_ember":{"grants":[{"label":"Example"}]}}"#,
        #"{"cedar_ember":{"grants":[{"resets_left":1},{"resets_left":null}]}}"#,
        #"{"cedar_ember":{"grants":[{"resets_left":"1"}]}}"#, #"{"cedar_ember":{"grants":[{"resets_left":true}]}}"#,
        #"{"cedar_ember":{"grants":[{"resets_left":-1}]}}"#,
        #"{"cedar_ember":{"grants":[{"resets_left":9000000000000000000}]}}"#,
    ])
    func aChangedShapeIsUnknown(body: String) throws {
        #expect(try read([entry(body)]) == nil)
    }

    @Test func aMissingCacheOrResponseIsUnknown() throws {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        #expect(ClaudeResetsReader(folder: missing).read() == nil)
        #expect(try read([]) == nil)
        #expect(try read([entry(Self.grants, address: "https://claude.ai/usage")]) == nil)
        #expect(try read([entry(Self.grants, status: 500)]) == nil)
        #expect(try read([entry(Self.grants, encoding: "br")]) == nil)
    }

    @Test(arguments: [
        "https://claude.ai/api/usage?cedar_ember=10", "https://claude.ai/api/usage?cedar_ember=1&cedar_ember=2",
        "https://claude.ai/api/usage?not_cedar_ember=1", "https://claude.ai/api/usage?cedar_ember",
        "https://claude.ai/api/usage?other=/usage?cedar_ember=1", "https://claude.ai/usage/other?cedar_ember=1",
        "https://claude.ai/other?next=/usage?cedar_ember=1", "https://claude.ai/other#/usage?cedar_ember=1",
        "https://claude.ai/api/example-usage?cedar_ember=1",
    ])
    func aNearMatchIsNotTheUsageResponse(address: String) throws {
        let other = entry(Self.grants, address: address)
        #expect(try read([other]) == nil)
        // Nor does a newer one hide the real response.
        #expect(try read([entry(#"{"cedar_ember":{"grants":[]}}"#), other])?.availableCount == 0)
    }

    @Test func otherParametersMayFollow() throws {
        #expect(try read([entry(Self.grants, address: "\(Self.usage)&example=1")])?.availableCount == 3)
    }

    @Test(arguments: [
        "example.com", "notclaude.ai", "claude.ai.example.com", "example.com/claude.ai",
    ])
    func anotherHostIsNotTheUsageResponse(host: String) throws {
        let address = "https://\(host)/api/organizations/1/usage?cedar_ember=1"
        #expect(try read([entry(Self.grants, address: address)]) == nil)
    }

    @Test(arguments: ["CLAUDE.AI", "api.claude.ai"])
    func claudeHostsCount(host: String) throws {
        let address = "https://\(host)/api/organizations/1/usage?cedar_ember=1"
        #expect(try read([entry(Self.grants, address: address)])?.availableCount == 3)
    }

    @Test func aKeyMayNameItsSites() throws {
        let site = "https://claude.ai"
        #expect(try read([entry(Self.grants, address: "_dk_\(site) \(site) \(Self.usage)")])?.availableCount == 3)
        // The sites' names are not the address.
        let other = "_dk_\(Self.usage) \(site) \(site)/other"
        #expect(try read([entry(Self.grants, address: other)]) == nil)
    }

    @Test(arguments: [0, 4, 6, UInt32.max])
    func anUnknownVersionIsUnknown(version: UInt32) throws {
        #expect(try read([entry(compressed: compress(Data(Self.grants.utf8)), version: version)]) == nil)
    }

    @Test func aFileReplacedAfterItWasChosenIsUnknown() {
        let modified = Date(timeIntervalSince1970: 1_000)
        let chosen = entry(Self.grants)
        #expect(ClaudeResetsReader.resets(file: chosen, modified: modified)?.availableCount == 3)
        let replaced = entry(Self.grants, address: "https://claude.ai/other")
        #expect(ClaudeResetsReader.resets(file: replaced, modified: modified) == nil)
    }

    @Test func aDamagedFileIsUnknown() throws {
        let file = entry(Self.grants)
        // Cut short anywhere, it neither reads nor crashes.
        for length in 0..<file.count { #expect(ChromiumCacheEntry(file: file.prefix(length)) == nil) }
        #expect(try read([file.dropLast()]) == nil)
        // A byte of the body, whose checksum then differs.
        var changed = file
        changed[24 + "1/0/\(Self.usage)".utf8.count + 20] ^= 1
        #expect(try read([changed]) == nil)
        // The size of the headers, larger than the file.
        var oversized = file
        oversized.replaceSubrange(file.count - 8..<file.count - 4, with: little(UInt32.max))
        #expect(try read([oversized]) == nil)
    }

    @Test func anOversizedFileOrBodyIsUnknown() throws {
        // Spaces around JSON are valid, so only the size makes it unreadable.
        let large = Self.grants + String(repeating: " ", count: ClaudeResetsReader.maxBodySize)
        #expect(try read([entry(large)]) == nil)
        #expect(try read([entry(compressed: Data(count: ClaudeResetsReader.maxFileSize))]) == nil)
    }
}
