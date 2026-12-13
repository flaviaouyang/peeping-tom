import Foundation

/// Parses `launchctl` output. The formats are undocumented, so every parser skips
/// lines it does not recognize rather than failing.
public enum Launchctl {
    /// Parses `launchctl list`: a header, then `PID<tab>Status<tab>Label` lines.
    ///
    /// - Parameter text: Command output.
    /// - Returns: Status by label.
    public static func list(_ text: String) -> [String: JobStatus] {
        statuses(text.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }, idleProcessID: nil)
    }

    /// Parses the `services = { ... }` block of `launchctl print system`, whose lines read
    /// `PID  status  label` with a PID of 0 for jobs not running.
    ///
    /// - Parameter text: Command output.
    /// - Returns: Status by label.
    public static func printServices(_ text: String) -> [String: JobStatus] {
        let rows = block(named: "services", in: text).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
        return statuses(rows, idleProcessID: 0)
    }

    /// Parses `launchctl print-disabled`: `"label" => disabled` or `=> enabled` lines.
    ///
    /// - Parameter text: Command output.
    /// - Returns: Whether each overridden label is disabled.
    public static func disabledOverrides(_ text: String) -> [String: Bool] {
        var overrides: [String: Bool] = [:]
        for line in block(named: "disabled services", in: text) {
            let parts = line.components(separatedBy: "=>").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].count > 2, parts[0].hasPrefix("\""), parts[0].hasSuffix("\"") else {
                continue
            }
            let label = String(parts[0].dropFirst().dropLast())
            switch parts[1] {
            case "disabled": overrides[label] = true
            case "enabled": overrides[label] = false
            default: continue
            }
        }
        return overrides
    }

    private static func statuses(_ rows: [[String]], idleProcessID: Int?) -> [String: JobStatus] {
        var result: [String: JobStatus] = [:]
        for row in rows where row.count == 3 {
            let pid = Int(row[0])
            guard pid != nil || row[0] == "-" else { continue }
            let runningPID = pid == idleProcessID ? nil : pid
            result[row[2]] = JobStatus(pid: runningPID, lastExitStatus: Int(row[1]))
        }
        return result
    }

    /// Lines between `name = {` and its closing `}`.
    private static func block(named name: String, in text: String) -> [String] {
        let lines = text.split(separator: "\n").map(String.init)
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "\(name) = {" })
        else { return [] }
        let body = lines[(start + 1)...]
        let end = body.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "}" } ?? body.endIndex
        return Array(body[..<end])
    }
}
