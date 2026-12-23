import Foundation

/// Reads Claude's usage from Claude Code, whose `/usage` command uses no model tokens, and its limit resets from
/// Claude Desktop's cache.
public struct ClaudeUsageReader: UsageReader {
    static let status = UsageTool.Call(arguments: ["auth", "status", "--json"])
    static let usage = UsageTool.Call(arguments: [
        "-p", "/usage", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
    ])

    private let tool: UsageTool
    private let resets: @Sendable () -> LimitResets?

    /// Creates a reader of the installed Claude Code and Claude Desktop.
    public init() {
        self.init(
            tool: .installed("claude", otherPlaces: ["~/.claude/local/claude"]),
            resets: { ClaudeResetsReader().read() })
    }

    init(tool: UsageTool, resets: @escaping @Sendable () -> LimitResets? = { nil }) {
        self.tool = tool
        self.resets = resets
    }

    /// Checks the usage. The limit resets are unknown when Claude Desktop hasn't kept them.
    ///
    /// - Returns: What the check found.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func read() async throws -> UsageReading {
        guard let executable = tool.find() else { return reading(.notInstalled) }
        // Signed out, it exits with a failure but still prints its status.
        let account = Self.account(try await tool.output(executable, Self.status))
        if account?["loggedIn"] as? Bool == false { return signedOut() }
        let output = try await tool.output(executable, Self.usage)
        guard let report = Self.report(output) else {
            let state = UsageTool.failure(output)
            // With an API key instead of a plan, Claude Code answers without a report.
            let hasNoPlan = account?["authMethod"] is String && account?["subscriptionType"] as? String == nil
            return state == .signedOut || (state == .outOfDate && hasNoPlan) ? signedOut() : reading(state)
        }
        guard let rates = report["rate_limits"] else { return reading(.outOfDate) }
        // Claude Code gives null when it couldn't get the usage itself.
        if rates is NSNull { return reading(.notAnswering) }
        guard let rows = (rates as? [String: Any])?["limits"] else { return reading(.outOfDate) }
        if rows is NSNull { return reading(.notAnswering) }
        guard let rows = rows as? [Any] else { return reading(.outOfDate) }
        let limits = rows.compactMap { ($0 as? [String: Any]).flatMap(Self.limit) }
        guard rows.isEmpty || !limits.isEmpty else { return reading(.outOfDate) }
        var reading = reading(.ready)
        reading.plan = UsageTool.planName((account?["subscriptionType"] ?? account?["planTier"]) as? String)
        reading.limits = limits
        reading.resets = resets()
        return reading
    }

    /// Claude Code is signed out, which says nothing of Claude Desktop and the resets it keeps.
    private func signedOut() -> UsageReading {
        var reading = reading(.signedOut)
        reading.resets = resets()
        return reading
    }

    private func reading(_ state: UsageState) -> UsageReading {
        UsageReading(vendor: .claude, state: state, readAt: Date())
    }

    /// Finds the account's status, printed as one object over several lines.
    private static func account(_ output: Subprocess.Output?) -> [String: Any]? {
        output.flatMap { JSON.object($0.lines.joined(separator: "\n")) }
    }

    /// Finds the usage report, which comes on one of the messages.
    private static func report(_ output: Subprocess.Output?) -> [String: Any]? {
        output?.lines.lazy.compactMap { JSON.object($0)?["usage_report"] as? [String: Any] }.first
    }

    /// Reads a limit, or nil for a kind the app doesn't show.
    private static func limit(_ row: [String: Any]) -> UsageLimit? {
        let window: UsageLimit.Window
        var scope: String?
        switch row["kind"] as? String {
        case "session": window = .session
        case "weekly_all": window = .weekly
        case "weekly_scoped":
            let model = (row["scope"] as? [String: Any])?["model"] as? [String: Any]
            guard let name = model?["display_name"] as? String else { return nil }
            window = .weekly
            scope = name
        default: return nil
        }
        // Claude Code leaves out the length, which its kinds fix.
        return UsageLimit(
            window: window, scope: scope, usedPercent: JSON.percent(row["percent"]),
            windowDuration: window == .session ? 5 * 3_600 : 7 * 86_400, resetsAt: JSON.date(row["resets_at"]))
    }
}
