import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct CodexUsageReaderTests {
    private static let opened = #"{"id":0,"result":{}}"#
    private static let limits = """
        {"id":1,"result":{"rateLimits":{"planType":"plus",\
        "primary":{"usedPercent":7,"windowDurationMins":300,"resetsAt":1797422400},\
        "secondary":{"usedPercent":89,"windowDurationMins":10080,"resetsAt":1797508800}},\
        "rateLimitResetCredits":{"availableCount":2,"credits":[\
        {"id":"example","title":"Example reset","status":"available","expiresAt":1797508800},{"id":"other"}]}}}
        """
    private static let tokens = """
        {"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-11-16","tokens":1000},\
        {"startDate":"2026-11-17","tokens":100},{"startDate":"2026-12-15","tokens":20},\
        {"startDate":"2026-12-16","tokens":3}]}}
        """

    private func read(_ lines: [String], end: Subprocess.Output.End = .finished) async throws -> UsageReading {
        try await CodexUsageReader(tool: tool { _ in .init(lines: lines, end: end) }).read()
    }

    @Test func everythingIsRead() async throws {
        let reading = try await read([Self.opened, #"{"method":"example/changed"}"#, Self.tokens, Self.limits])
        #expect(reading.vendor == .chatGPT)
        #expect(reading.state == .ready)
        #expect(reading.plan == "Plus")
        #expect(
            reading.limits == [
                UsageLimit(
                    window: .session, usedPercent: 7, windowDuration: 18_000, resetsAt: date("2026-12-16T12:00:00Z")),
                UsageLimit(
                    window: .weekly, usedPercent: 89, windowDuration: 604_800, resetsAt: date("2026-12-17T12:00:00Z")),
            ])
        #expect(
            reading.resets
                == LimitResets(
                    availableCount: 2,
                    resets: [
                        .init(title: "Example reset", status: "available", expiresAt: date("2026-12-17T12:00:00Z")),
                        .init(title: nil, status: nil, expiresAt: nil),
                    ]))
        let tokens = try #require(reading.tokens)
        let now = date("2026-12-16T12:00:00Z")
        #expect(tokens.total(now: now, timeZone: .gmt) == 3)
        #expect(tokens.total(endingDaysAgo: 1, now: now, timeZone: .gmt) == 20)
        #expect(tokens.total(endingDaysAgo: 2, now: now, timeZone: .gmt) == 0)
        #expect(tokens.total(ofDays: 30, now: now, timeZone: .gmt) == 123)
    }

    @Test func missingFieldsAreUnknownNotZero() async throws {
        let sparse = #"{"id":1,"result":{"rateLimits":{"primary":{},"secondary":null}}}"#
        let reading = try await read([Self.opened, sparse, #"{"id":2,"result":{"dailyUsageBuckets":null}}"#])
        #expect(reading.state == .ready)
        #expect(reading.plan == nil)
        #expect(reading.limits == [UsageLimit(window: .session, usedPercent: nil, windowDuration: nil, resetsAt: nil)])
        #expect(reading.resets == nil)
        #expect(reading.tokens == nil)
        let uncounted = #"{"id":1,"result":{"rateLimits":{},"rateLimitResetCredits":{}}}"#
        #expect(try await read([uncounted]).resets == LimitResets(availableCount: nil, resets: nil))
        let none = #"{"id":1,"result":{"rateLimits":{},"rateLimitResetCredits":{"availableCount":0,"credits":[]}}}"#
        #expect(try await read([none]).resets == LimitResets(availableCount: 0, resets: []))
    }

    @Test(arguments: [
        "2026-02-30", "2026-13-01", "2026-00-10", "2026-12-6", "16-12-2026", "2026/12/16", "20261216",
        "2026-12-16T00:00:00Z", "1797422400", "",
    ])
    func aDayThatCannotBeReadMakesTheTokensUnknown(day: String) async throws {
        let tokens = """
            {"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-15","tokens":20},\
            {"startDate":"\(day)","tokens":3}]}}
            """
        let reading = try await read([Self.opened, Self.limits, tokens])
        #expect(reading.limits.count == 2)
        #expect(reading.tokens == nil)
    }

    @Test func aLeapDayIsADay() {
        #expect(TokenHistory.isDay("2028-02-29"))
        #expect(!TokenHistory.isDay("2026-02-29"))
    }

    @Test(arguments: ["true", "1e30", "-1"])
    func oddNumbersAreUnknown(odd: String) async throws {
        let line = """
            {"id":1,"result":{"rateLimits":{\
            "primary":{"usedPercent":\(odd),"windowDurationMins":\(odd),"resetsAt":\(odd)}},\
            "rateLimitResetCredits":{"availableCount":\(odd),"credits":[{"title":"Example","expiresAt":\(odd)}]}}}
            """
        let tokens = #"{"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-16","tokens":\#(odd)}]}}"#
        let reading = try await read([Self.opened, line, tokens])
        #expect(reading.state == .ready)
        #expect(reading.limits == [UsageLimit(window: .session, usedPercent: nil, windowDuration: nil, resetsAt: nil)])
        #expect(
            reading.resets
                == LimitResets(availableCount: nil, resets: [.init(title: "Example", status: nil, expiresAt: nil)]))
        #expect(reading.tokens == nil)
        // `true` is no request's number either.
        #expect(try await read([Self.opened, #"{"id":true,"result":{"rateLimits":{}}}"#]).state != .ready)
    }

    @Test func aWeeklyWindowInTheFirstPlaceIsWeekly() async throws {
        let line = #"{"id":1,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080}}}}"#
        #expect(try await read([Self.opened, line]).limits.map(\.window) == [.weekly])
    }

    @Test func limitsComeWithoutTokenCounts() async throws {
        let refused = #"{"id":2,"error":{"code":-32601,"message":"Method not found"}}"#
        for (lines, end) in [([Self.limits, refused], Subprocess.Output.End.finished), ([Self.limits], .timedOut)] {
            let reading = try await read([Self.opened] + lines, end: end)
            #expect(reading.state == .ready)
            #expect(reading.limits.count == 2)
            #expect(reading.tokens == nil)
        }
        let odd = #"{"id":2,"result":{"dailyUsageBuckets":[{"startDate":"2026-12-16"}]}}"#
        #expect(try await read([Self.limits, odd]).tokens == nil)
    }

    @Test(arguments: [
        (-32600, "codex account authentication required to read rate limits", UsageState.signedOut),
        (-32601, "no such thing", .outOfDate),
        (-32600, "Invalid request: unknown variant `account/rateLimits/read`", .outOfDate),
        (-32603, "failed to fetch codex rate limits", .notAnswering),
    ])
    func anErrorSaysWhy(code: Int, message: String, state: UsageState) async throws {
        let line = #"{"id":1,"error":{"code":\#(code),"message":"\#(message)"}}"#
        #expect(try await read([Self.opened, line, Self.tokens]).state == state)
    }

    @Test func noAnswerSaysWhy() async throws {
        #expect(try await read([Self.opened], end: .timedOut).state == .notAnswering)
        #expect(try await read([], end: .timedOut).state == .notAnswering)
        #expect(try await read(["error: unrecognized subcommand 'app-server'"], end: .failed).state == .outOfDate)
        #expect(try await read([Self.opened, #"{"id":1,"result":{"other":1}}"#]).state == .outOfDate)
    }

    @Test func theConversationWaitsForBothAnswers() throws {
        var conversation = try #require(CodexUsageReader.call.conversation)
        #expect(conversation.receive("not JSON") == .wait)
        #expect(conversation.receive(Self.opened) == .send(conversation.followUps))
        #expect(conversation.receive(#"{"id":1,"method":"example/ask"}"#) == .wait)
        #expect(conversation.receive(Self.tokens) == .wait)
        #expect(conversation.receive(Self.limits) == .finish)
        var refused = try #require(CodexUsageReader.call.conversation)
        #expect(refused.receive(#"{"id":0,"error":{"code":1,"message":"no"}}"#) == .finish)
    }

    @Test func everyMessageSentIsJSON() throws {
        let conversation = try #require(CodexUsageReader.call.conversation)
        let messages = ([conversation.opening] + conversation.followUps).map { JSON.object($0)?["method"] as? String }
        #expect(messages == ["initialize", "initialized", "account/rateLimits/read", "account/usage/read"])
    }
}
