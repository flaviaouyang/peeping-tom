import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct AntigravityUsageReaderTests {
    private func read(
        _ lines: [String], errors: [String] = [], end: Subprocess.Output.End = .finished
    ) async throws -> UsageReading {
        try await AntigravityUsageReader(tool: tool { _ in .init(lines: lines, errors: errors, end: end) }).read()
    }

    private func answer(_ groups: String) -> [String] {
        [#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":\#(groups)}}}"#]
    }

    @Test func limitsAreReadPerGroup() async throws {
        let reading = try await read(
            answer(
                """
                [{"name":"Gemini Models","buckets":[\
                {"window":"weekly","remaining_fraction":0.25,"reset_time":"2026-12-20T12:00:00Z"},\
                {"window":"5h","remaining_fraction":1},{"window":"example","remaining_fraction":1}]},\
                {"name":"Example and Sample models","buckets":[{"window":"weekly"}]}]
                """))
        #expect(reading.vendor == .antigravity)
        #expect(reading.state == .ready)
        #expect(reading.plan == nil)
        #expect(
            reading.limits == [
                UsageLimit(
                    window: .weekly, scope: "Gemini", usedPercent: 75, windowDuration: 604_800,
                    resetsAt: date("2026-12-20T12:00:00Z")),
                UsageLimit(window: .session, scope: "Gemini", usedPercent: 0, windowDuration: 18_000, resetsAt: nil),
                UsageLimit(window: .weekly, scope: "Other", usedPercent: nil, windowDuration: 604_800, resetsAt: nil),
            ])
    }

    @Test(arguments: ["false", "true", "-0.5", "1.5", "1e30", #""0.5""#, "null"])
    func anOddShareIsUnknown(fraction: String) async throws {
        let group = #"[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":\#(fraction)}]}]"#
        let reading = try await read(answer(group))
        #expect(reading.limits.map(\.usedPercent) == [nil])
        var alerts = UsageAlerts()
        #expect(alerts.judge(VendorUsage(reading), at: Date()).isEmpty)
    }

    @Test func severalOtherGroupsKeepTheirNames() async throws {
        let bucket = #""buckets":[{"window":"5h"}]"#
        let groups = "[{\"name\":\"Example models\",\(bucket)},{\"name\":\"Sample models\",\(bucket)},{\(bucket)}]"
        #expect(try await read(answer(groups)).limits.map(\.scope) == ["Example", "Sample", "Other"])
    }

    @Test func noLimitsSaysWhy() async throws {
        #expect(try await read(answer("[]")).state == .ready)
        #expect(try await read(answer(#"[{"name":"Gemini Models"}]"#)).state == .outOfDate)
        #expect(try await read([#"{"status":"SUCCESS"}"#]).state == .outOfDate)
        #expect(try await read([#"{"status":"ERROR","error":"offline"}"#]).state == .notAnswering)
        #expect(try await read([#"{"status":"ERROR","error":"You are not signed in."}"#]).state == .signedOut)
        #expect(try await read([], errors: ["not signed in; run 'agy login'"], end: .failed).state == .signedOut)
        #expect(try await read([], errors: ["flag provided but not defined: -json"], end: .failed).state == .outOfDate)
        #expect(try await read([], end: .timedOut).state == .notAnswering)
    }

    /// `agy acp` would leave an empty conversation in the user's list at every check.
    @Test func onlyUsageIsAskedFor() async throws {
        let calls = Calls()
        _ = try await AntigravityUsageReader(tool: tool(calls: calls) { _ in .init(lines: []) }).read()
        #expect(await calls.all == [UsageTool.Call(arguments: ["usage", "--json"])])
    }
}
