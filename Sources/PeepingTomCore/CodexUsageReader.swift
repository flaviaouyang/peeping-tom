import Foundation

/// Reads ChatGPT's usage from Codex's app server.
public struct CodexUsageReader: UsageReader {
    static let limitsID = 1
    static let tokensID = 2
    static let call = UsageTool.Call(
        arguments: ["app-server"],
        conversation: RPCConversation(
            opening: #"{"id":0,"method":"initialize","params":{"clientInfo":{"name":"peeping-tom","version":"1"}}}"#,
            followUps: [
                #"{"method":"initialized"}"#,
                #"{"id":\#(limitsID),"method":"account/rateLimits/read"}"#,
                #"{"id":\#(tokensID),"method":"account/usage/read"}"#,
            ],
            awaited: [limitsID, tokensID]))

    private let tool: UsageTool

    /// Creates a reader of the installed Codex, on its own or inside the ChatGPT app.
    public init() {
        self.init(
            tool: .installed(
                "codex", otherPlaces: ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex"]))
    }

    init(tool: UsageTool) {
        self.tool = tool
    }

    /// Checks the usage. Without the token counts, which older versions don't give, the limits still come.
    ///
    /// - Returns: What the check found.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func read() async throws -> UsageReading {
        guard let executable = tool.find() else { return reading(.notInstalled) }
        let output = try await tool.output(executable, Self.call)
        let replies = RPCConversation.replies(in: output?.lines ?? [])
        switch replies[Self.limitsID] ?? replies[0] {
        case .failure(let code, let message):
            let isUnknownMethod = code == -32601
            return reading(isUnknownMethod ? .outOfDate : UsageTool.failure(message))
        case .result(let result) where replies[Self.limitsID] != nil:
            guard let rates = result["rateLimits"] as? [String: Any] else { return reading(.outOfDate) }
            var reading = reading(.ready)
            reading.plan = UsageTool.planName(rates["planType"] as? String)
            reading.limits = [("primary", .session), ("secondary", .weekly)].compactMap {
                Self.limit(rates[$0], position: $1)
            }
            reading.resets = Self.resets(result["rateLimitResetCredits"])
            if case .result(let usage) = replies[Self.tokensID] {
                reading.tokens = Self.tokens(usage["dailyUsageBuckets"])
            }
            return reading
        case .result:
            // It opened the conversation, then left the question unanswered.
            return reading(.notAnswering)
        case nil:
            return reading(UsageTool.failure(output))
        }
    }

    private func reading(_ state: UsageState) -> UsageReading {
        UsageReading(vendor: .chatGPT, state: state, readAt: Date())
    }

    /// Reads a window. Its length, at most a leap year, says which one it is, since a plan can have only a weekly one, in the first place.
    private static func limit(_ value: Any?, position: UsageLimit.Window) -> UsageLimit? {
        guard let value = value as? [String: Any] else { return nil }
        let duration = JSON.number(value["windowDurationMins"], in: 1...527_040).map { $0 * 60 }
        return UsageLimit(
            window: duration.map { $0 > 86_400 ? .weekly : .session } ?? position,
            usedPercent: JSON.percent(value["usedPercent"]), windowDuration: duration,
            resetsAt: JSON.unixDate(value["resetsAt"]))
    }

    private static func resets(_ value: Any?) -> LimitResets? {
        guard let value = value as? [String: Any] else { return nil }
        let credits = (value["credits"] as? [Any])?.compactMap { $0 as? [String: Any] }
        return LimitResets(
            availableCount: JSON.integer(value["availableCount"], in: 0...1_000_000),
            resets: credits?.map {
                LimitResets.Reset(
                    title: $0["title"] as? String, status: $0["status"] as? String,
                    expiresAt: JSON.unixDate($0["expiresAt"]))
            })
    }

    /// Reads the days, or nil when one of them can't be read, since the totals would then be too low.
    private static func tokens(_ value: Any?) -> TokenHistory? {
        guard let buckets = value as? [Any] else { return nil }
        var days: [String: Int] = [:]
        for bucket in buckets {
            guard let bucket = bucket as? [String: Any], let day = bucket["startDate"] as? String,
                TokenHistory.isDay(day),
                let tokens = JSON.integer(bucket["tokens"], in: 0...1_000_000_000_000_000)
            else { return nil }
            days[day] = tokens
        }
        return TokenHistory(days: days)
    }
}
