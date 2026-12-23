import Foundation

/// Reads Antigravity's usage from its `agy` command.
///
/// The plan stays unknown. Only `agy acp` gives it, in answer to `session/new`, and that adds an empty conversation to
/// the user's list: `session/close` leaves it there and the protocol has no way to delete it.
public struct AntigravityUsageReader: UsageReader {
    static let call = UsageTool.Call(arguments: ["usage", "--json"])

    private let tool: UsageTool

    /// Creates a reader of the installed Antigravity.
    public init() {
        self.init(tool: .installed("agy"))
    }

    init(tool: UsageTool) {
        self.tool = tool
    }

    /// Checks the usage.
    ///
    /// - Returns: What the check found.
    /// - Throws: `CancellationError` when the task is cancelled.
    public func read() async throws -> UsageReading {
        guard let executable = tool.find() else { return reading(.notInstalled) }
        let output = try await tool.output(executable, Self.call)
        let answer = output.flatMap { JSON.object($0.lines.joined(separator: "\n")) }
        let data = (answer?["command"] as? [String: Any])?["data"] as? [String: Any]
        guard let groups = data?["groups"] as? [Any] else {
            let state = UsageTool.failure(output)
            let hasFailed = (answer?["status"] as? String).map { $0 != "SUCCESS" } ?? false
            return reading(state == .outOfDate && hasFailed ? .notAnswering : state)
        }
        let limits = Self.limits(groups.compactMap { $0 as? [String: Any] })
        guard groups.isEmpty || !limits.isEmpty else { return reading(.outOfDate) }
        var reading = reading(.ready)
        reading.limits = limits
        return reading
    }

    private func reading(_ state: UsageState) -> UsageReading {
        UsageReading(vendor: .antigravity, state: state, readAt: Date())
    }

    private static func limits(_ groups: [[String: Any]]) -> [UsageLimit] {
        let names = groups.map { $0["name"] as? String ?? "" }
        let others = names.filter { !$0.hasPrefix("Gemini") }.count
        return zip(groups, names).flatMap { group, name -> [UsageLimit] in
            let short = name.replacing(#/ [Mm]odels$/#, with: "")
            // The group of every other company's models has a long name; with several, only the names tell them apart.
            let scope = name.hasPrefix("Gemini") || (others > 1 && !short.isEmpty) ? short : "Other"
            return (group["buckets"] as? [Any] ?? []).compactMap {
                ($0 as? [String: Any]).flatMap { limit($0, scope: scope) }
            }
        }
    }

    private static func limit(_ bucket: [String: Any], scope: String) -> UsageLimit? {
        let window: UsageLimit.Window
        switch bucket["window"] as? String {
        case "5h": window = .session
        case "weekly": window = .weekly
        default: return nil
        }
        return UsageLimit(
            window: window, scope: scope,
            usedPercent: (bucket["remaining_fraction"] as? Double).map { min(max((1 - $0) * 100, 0), 100) },
            windowDuration: window == .session ? 5 * 3_600 : 7 * 86_400, resetsAt: JSON.date(bucket["reset_time"]))
    }
}
