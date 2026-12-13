import Foundation

/// Reads launchd.plist(5) job definitions.
public enum LaunchdPlist {
    private static let calendarKeys = ["Minute", "Hour", "Day", "Weekday", "Month"]
    private static let onDemandKeys = ["MachServices", "Sockets", "LaunchEvents"]

    /// Reads and parses a plist file.
    ///
    /// - Parameters:
    ///   - url: Path of the plist.
    ///   - source: Where the plist was found.
    /// - Returns: The job, or `nil` if the file is unreadable or not a dictionary.
    public static func job(at url: URL, source: JobSource) -> Job? {
        guard let data = try? Data(contentsOf: url),
            let dictionary = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return job(from: dictionary, path: url.path, source: source)
    }

    /// Builds a job from a parsed plist dictionary.
    ///
    /// - Parameters:
    ///   - plist: The plist's top-level dictionary.
    ///   - path: Path of the plist; its file name stands in for a missing label.
    ///   - source: Where the plist was found.
    /// - Returns: The job.
    public static func job(from plist: [String: Any], path: String, source: JobSource) -> Job {
        let fallbackLabel = URL(filePath: path).deletingPathExtension().lastPathComponent
        let outPath = plist["StandardOutPath"] as? String
        let errorPath = plist["StandardErrorPath"] as? String
        return Job(
            label: plist["Label"] as? String ?? fallbackLabel,
            source: source,
            path: path,
            command: command(from: plist),
            triggers: triggers(from: plist),
            isDisabled: plist["Disabled"] as? Bool ?? false,
            sessionTypes: (plist["LimitLoadToSessionType"] as? [String])
                ?? (plist["LimitLoadToSessionType"] as? String).map { [$0] },
            logPaths: [outPath, errorPath == outPath ? nil : errorPath].compactMap { $0 }
        )
    }

    private static func command(from plist: [String: Any]) -> [String] {
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        guard let program = plist["Program"] as? String else { return arguments }
        return [program] + arguments.dropFirst()
    }

    private static func triggers(from plist: [String: Any]) -> [Trigger] {
        var triggers: [Trigger] = calendarSchedules(from: plist["StartCalendarInterval"]).map { .calendar($0) }
        if let seconds = plist["StartInterval"] as? Int, seconds > 0 {
            triggers.append(.interval(seconds: seconds))
        }
        if plist["RunAtLoad"] as? Bool == true {
            triggers.append(.atLoad)
        }
        if isKeptAlive(plist["KeepAlive"]) {
            triggers.append(.keepAlive)
        }
        if let paths = plist["WatchPaths"] as? [String], !paths.isEmpty {
            triggers.append(.watchPaths(paths))
        }
        if let paths = plist["QueueDirectories"] as? [String], !paths.isEmpty {
            triggers.append(.queueDirectories(paths))
        }
        if plist["StartOnMount"] as? Bool == true {
            triggers.append(.startOnMount)
        }
        if triggers.isEmpty || onDemandKeys.contains(where: { plist[$0] != nil }) {
            triggers.append(.onDemand)
        }
        return triggers
    }

    private static func calendarSchedules(from value: Any?) -> [CalendarSchedule] {
        let entries: [[String: Any]] =
            switch value {
            case let single as [String: Any]: [single]
            case let many as [Any]: many.compactMap { $0 as? [String: Any] }
            default: []
            }
        return entries.map { entry in
            let fields = calendarKeys.map { key in (entry[key] as? Int).map { [$0] } }
            return CalendarSchedule(
                minutes: fields[0], hours: fields[1], days: fields[2], weekdays: fields[3], months: fields[4])
        }
    }

    private static func isKeptAlive(_ value: Any?) -> Bool {
        switch value {
        case let flag as Bool: flag
        case let conditions as [String: Any]: !conditions.isEmpty
        default: false
        }
    }
}
