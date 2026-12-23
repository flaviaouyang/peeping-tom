import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ClaudeUsageReaderTests {
    private static let signedIn = [
        "{", #""loggedIn": true, "authMethod": "claude.ai","#, #""subscriptionType": "pro"}"#,
    ]

    private func read(
        account: [String] = signedIn, _ lines: [String], errors: [String] = [], end: Subprocess.Output.End = .finished
    ) async throws -> UsageReading {
        try await ClaudeUsageReader(
            tool: tool { call in
                call == ClaudeUsageReader.status
                    ? .init(lines: account) : .init(lines: lines, errors: errors, end: end)
            }
        ).read()
    }

    private func report(_ rates: String) -> [String] {
        [
            #"{"type":"system","subtype":"init"}"#, "not JSON",
            #"{"type":"assistant","usage_report":{"rate_limits":\#(rates)}}"#, #"{"type":"result"}"#,
        ]
    }

    @Test func limitsAndPlanAreRead() async throws {
        let reading = try await read(
            report(
                """
                {"limits":[\
                {"kind":"session","percent":12,"resets_at":"2026-12-16T15:00:00.5+00:00"},\
                {"kind":"weekly_all","percent":34.5,"resets_at":null},\
                {"kind":"weekly_scoped","percent":56,"resets_at":"2026-12-20T12:00:00Z",\
                "scope":{"model":{"display_name":"Fable"}}},\
                {"kind":"weekly_scoped","percent":1,"scope":{"surface":{"display_name":"Example"}}},\
                {"kind":"example","percent":2}]}
                """))
        #expect(reading.vendor == .claude)
        #expect(reading.state == .ready)
        #expect(reading.plan == "Pro")
        #expect(reading.resets == nil)
        #expect(reading.tokens == nil)
        #expect(
            reading.limits == [
                UsageLimit(
                    window: .session, usedPercent: 12, windowDuration: 18_000, resetsAt: date("2026-12-16T15:00:00Z")),
                UsageLimit(window: .weekly, usedPercent: 34.5, windowDuration: 604_800, resetsAt: nil),
                UsageLimit(
                    window: .weekly, scope: "Fable", usedPercent: 56, windowDuration: 604_800,
                    resetsAt: date("2026-12-20T12:00:00Z")),
            ])
    }

    @Test(arguments: ["true", "false", "-1", "101", "1e30", #""95""#])
    func anOddPercentageIsUnknown(percent: String) async throws {
        let reading = try await read(report(#"{"limits":[{"kind":"session","percent":\#(percent)}]}"#))
        #expect(reading.limits.map(\.usedPercent) == [nil])
    }

    @Test func resetsComeWithAReadyReadingAndWhileSignedOut() async throws {
        let resets = LimitResets(availableCount: 2, resets: nil, readAt: date("2026-12-16T15:00:00Z"))
        let lines = report(#"{"limits":[]}"#)
        let ready = tool { .init(lines: $0 == ClaudeUsageReader.status ? Self.signedIn : lines) }
        #expect(try await ClaudeUsageReader(tool: ready, resets: { resets }).read().resets == resets)
        let signedOut = tool { _ in .init(lines: [#"{"loggedIn": false}"#], end: .failed) }
        #expect(try await ClaudeUsageReader(tool: signedOut, resets: { resets }).read().resets == resets)
        let failing = tool { .init(lines: $0 == ClaudeUsageReader.status ? Self.signedIn : [], end: .timedOut) }
        #expect(try await ClaudeUsageReader(tool: failing, resets: { resets }).read().resets == nil)
    }

    @Test func aMissingFieldIsUnknownNotZero() async throws {
        let reading = try await read(account: ["not JSON"], report(#"{"limits":[{"kind":"session"}]}"#))
        #expect(reading.state == .ready)
        #expect(reading.plan == nil)
        #expect(reading.limits.map(\.usedPercent) == [nil])
        #expect(reading.limits.map(\.resetsAt) == [nil])
    }

    @Test(arguments: [
        ("null", UsageState.notAnswering), (#"{"limits":null}"#, .notAnswering), (#"{"limits":[]}"#, .ready),
        ("{}", .outOfDate), (#"{"limits":"many"}"#, .outOfDate), (#"{"limits":[{"kind":"example"}]}"#, .outOfDate),
    ])
    func aReportWithoutLimitsSaysWhy(rates: String, state: UsageState) async throws {
        let reading = try await read(report(rates))
        #expect(reading.state == state)
        #expect(reading.limits.isEmpty)
    }

    @Test func signedOutIsNotAskedForUsage() async throws {
        let calls = Calls()
        let signedOut = tool(calls: calls) { _ in .init(lines: [#"{"loggedIn": false}"#], end: .failed) }
        #expect(try await ClaudeUsageReader(tool: signedOut).read().state == .signedOut)
        #expect(await calls.all == [ClaudeUsageReader.status])
    }

    @Test func noReportSaysWhy() async throws {
        let answer = [#"{"type":"result","result":"Usage"}"#]
        #expect(try await read(answer).state == .outOfDate)
        #expect(try await read(account: [#"{"loggedIn":true,"authMethod":"example"}"#], answer).state == .signedOut)
        #expect(try await read(["Not logged in"], end: .failed).state == .signedOut)
        #expect(try await read([], errors: ["error: unknown option '--x'"], end: .failed).state == .outOfDate)
        #expect(try await read([], end: .timedOut).state == .notAnswering)
    }
}
