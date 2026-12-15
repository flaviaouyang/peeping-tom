import Foundation

/// Reads a crontab(5) file into jobs.
public enum Crontab {
    private static let monthNames = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]
    private static let weekdayNames = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let shortcuts: [String: String] = [
        "@yearly": "0 0 1 1 *",
        "@annually": "0 0 1 1 *",
        "@monthly": "0 0 1 * *",
        "@weekly": "0 0 * * 0",
        "@daily": "0 0 * * *",
        "@midnight": "0 0 * * *",
        "@hourly": "0 * * * *",
    ]

    /// Parses every schedule line of a user crontab, following Vixie cron (macOS); comments, blank lines,
    /// environment settings and malformed lines are skipped.
    ///
    /// - Parameter text: Output of `crontab -l`.
    /// - Returns: One job per schedule line, labelled by line number.
    public static func jobs(from text: String) -> [Job] {
        text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let parsed = parse(line: line) else { return nil }
            return Job(
                label: "crontab line \(index + 1)",
                source: .cron,
                command: ["/bin/sh", "-c", parsed.command],
                triggers: [parsed.trigger],
                triggerSource: line,
                origin: "crontab"
            )
        }
    }

    /// Parses one crontab line.
    ///
    /// - Parameter line: A trimmed, non-comment line.
    /// - Returns: The trigger and command, or `nil` for an environment setting or a malformed line.
    static func parse(line: String) -> (trigger: Trigger, command: String)? {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let head = words.first else { return nil }
        if head.hasPrefix("@") {
            let command = words.dropFirst().joined(separator: " ")
            guard !command.isEmpty else { return nil }
            if head == "@reboot" { return (.atLoad, command) }
            guard let expanded = shortcuts[head],
                let schedule = schedule(fields: expanded.split(separator: " ").map(String.init))
            else { return nil }
            return (.calendar(schedule), command)
        }
        guard words.count > 5, let schedule = schedule(fields: Array(words.prefix(5))) else { return nil }
        return (.calendar(schedule), words.dropFirst(5).joined(separator: " "))
    }

    private static func schedule(fields: [String]) -> CalendarSchedule? {
        guard fields.count == 5,
            let minutes = values(fields[0], range: 0...59),
            let hours = values(fields[1], range: 0...23),
            let days = values(fields[2], range: 1...31),
            let months = values(fields[3], range: 1...12, names: monthNames, nameOffset: 1),
            let weekdays = values(fields[4], range: 0...7, names: weekdayNames, nameOffset: 0)
        else { return nil }
        return CalendarSchedule(
            minutes: minutes.wildcard ? nil : minutes.values,
            hours: hours.wildcard ? nil : hours.values,
            days: days.wildcard ? nil : days.values,
            weekdays: weekdays.wildcard ? nil : weekdays.values,
            months: months.wildcard ? nil : months.values,
            requiresDayAndWeekday: !days.wildcard && !weekdays.wildcard
                && (fields[2].hasPrefix("*") || fields[4].hasPrefix("*"))
        )
    }

    /// Expands one field: `*`, lists, ranges, steps and three-letter names.
    private static func values(
        _ field: String,
        range: ClosedRange<Int>,
        names: [String] = [],
        nameOffset: Int = 0
    ) -> (values: [Int], wildcard: Bool)? {
        if field == "*" { return ([], true) }
        var result: [Int] = []
        for part in field.lowercased().split(separator: ",", omittingEmptySubsequences: false) {
            let pieces = part.split(separator: "/", omittingEmptySubsequences: false)
            guard pieces.count <= 2 else { return nil }
            var step = 1
            if pieces.count == 2 {
                guard let parsed = Int(pieces[1]), parsed > 0 else { return nil }
                step = parsed
            }
            let span: ClosedRange<Int>
            if pieces[0] == "*" {
                span = range
            } else {
                let bounds = pieces[0].split(separator: "-", omittingEmptySubsequences: false)
                guard (1...2).contains(bounds.count) else { return nil }
                let numbers = bounds.compactMap { number(String($0), names: names, nameOffset: nameOffset) }
                guard numbers.count == bounds.count, let low = numbers.first, let high = numbers.last,
                    low <= high, range.contains(low), range.contains(high)
                else { return nil }
                span = pieces.count == 2 && bounds.count == 1 ? low...range.upperBound : low...high
            }
            result.append(contentsOf: stride(from: span.lowerBound, through: span.upperBound, by: step))
        }
        return (result, false)
    }

    private static func number(_ text: String, names: [String], nameOffset: Int) -> Int? {
        if !text.isEmpty, text.allSatisfy(\.isASCII), text.allSatisfy(\.isNumber) { return Int(text) }
        return names.firstIndex(of: text).map { $0 + nameOffset }
    }
}
