import Foundation

extension CalendarSchedule {
    private static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// Plain-English summary with 24-hour times, such as "Every day at 09:00" or "Mondays at 08:30".
    public var summary: String {
        guard !isEmpty else { return "Never (a value is out of range)" }
        let day = dayPhrase(saysEveryDay: hours != nil)
        let text: String =
            switch (hours, minutes) {
            case (let hours?, let minutes?):
                "\(day) at \(list(hours.flatMap { hour in minutes.map { String(format: "%02d:%02d", hour, $0) } }))"
            case (let hours?, nil):
                "\(day), every minute of hour \(list(hours.map { String(format: "%02d", $0) }))"
            case (nil, let minutes):
                [minutePhrase(minutes), day.isEmpty ? nil : day].compactMap { $0 }.joined(separator: ", ")
            }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private func minutePhrase(_ minutes: [Int]?) -> String {
        guard let minutes else { return "every minute" }
        return minutes == [0] ? "every hour" : "every hour at \(list(minutes.map { String(format: ":%02d", $0) }))"
    }

    /// The days part; `saysEveryDay` false leaves out "every day", for phrases that
    /// already say how often within the day.
    private func dayPhrase(saysEveryDay: Bool) -> String {
        let dayText = days.map { days in
            switch days.count {
            case 1: "on day \(days[0]) of the month"
            case ...6: "on days \(list(days.map(String.init))) of the month"
            default: "on days \(list(days.map(String.init)))"
            }
        }
        let weekdayText = weekdays.map { list($0.map { Self.weekdayNames[$0] + "s" }) }
        let monthText = months.map { "in \(list($0.map { Self.monthNames[$0 - 1] }))" }
        let when: String? =
            switch (dayText, weekdayText) {
            case (nil, nil): saysEveryDay ? "every day" : nil
            case (let day?, nil): day
            case (nil, let weekday?): weekday
            case (let day?, let weekday?): requiresDayAndWeekday ? "\(day), only on \(weekday)" : "\(day) or \(weekday)"
            }
        return [when, monthText].compactMap { $0 }.joined(separator: " ")
    }

    private func list(_ items: [String]) -> String {
        let shown = items.count > 6 ? Array(items.prefix(5)) + ["\(items.count - 5) others"] : items
        guard shown.count > 1 else { return shown.first ?? "" }
        return shown.dropLast().joined(separator: ", ") + " and " + shown.last!
    }
}

extension Trigger {
    /// Plain-English summary of the trigger.
    public var summary: String {
        switch self {
        case .calendar(let schedule): schedule.summary
        case .interval(let seconds): Trigger.intervalSummary(seconds)
        case .atLoad: "When loaded (at login or boot)"
        case .keepAlive: "Kept running"
        case .watchPaths(let paths):
            "When \(paths.count == 1 ? "a watched path" : "one of \(paths.count) watched paths") changes"
        case .queueDirectories: "When a queue directory has files"
        case .startOnMount: "When a volume is mounted"
        case .onDemand: "When the system asks for it"
        }
    }

    private static func intervalSummary(_ seconds: Int) -> String {
        let units = [(86_400, "day"), (3_600, "hour"), (60, "minute"), (1, "second")]
        let (size, name) = units.first { seconds % $0.0 == 0 }!
        let count = seconds / size
        return count == 1 ? "Every \(name)" : "Every \(count) \(name)s"
    }
}
