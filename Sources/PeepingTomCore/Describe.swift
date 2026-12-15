import Foundation

extension CalendarSchedule {
    fileprivate static let weekdayNames = [
        "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
    ]
    fileprivate static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// Plain-English summary, such as "Every day at 09:00" or "Mondays at 8:30AM".
    ///
    /// - Parameter clock: How times read; 24-hour unless given.
    /// - Returns: The summary.
    public func summary(_ clock: ClockStyle = .twentyFourHour) -> String {
        guard !isEmpty else { return "Never (a value is out of range)" }
        let day = dayPhrase(saysEveryDay: hours != nil)
        let text: String =
            switch (hours, minutes) {
            case (let hours?, let minutes?) where isHourlyRange:
                "\(day), hourly from \(clock.time(hour: hours.first!, minute: minutes[0]))"
                    + " to \(clock.time(hour: hours.last!, minute: minutes[0]))"
            case (let hours?, let minutes?):
                "\(day) at \(list(times(hours, minutes, clock)))"
            case (let hours?, nil):
                "\(day), every minute of \(hourPhrase(hours, clock))"
            case (nil, let minutes):
                [minutePhrase(minutes), day.isEmpty ? nil : day].compactMap { $0 }.joined(separator: ", ")
            }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The hours a schedule fills every minute of: "hour 09 and 14", or "the 9AM and 2PM hours".
    private func hourPhrase(_ hours: [Int], _ clock: ClockStyle) -> String {
        let names = list(hours.map(clock.hour))
        switch clock {
        case .twentyFourHour: return "hour \(names)"
        case .twelveHour: return "the \(names) hour\(hours.count == 1 ? "" : "s")"
        }
    }

    /// Every pairing of the hours and minutes as times of day, in order.
    private func times(_ hours: [Int], _ minutes: [Int], _ clock: ClockStyle) -> [String] {
        hours.flatMap { hour in minutes.map { clock.time(hour: hour, minute: $0) } }
    }

    private func minutePhrase(_ minutes: [Int]?) -> String {
        guard let minutes else { return "every minute" }
        return minutes == [0] ? "every hour" : "every hour at \(list(minutes.map { String(format: ":%02d", $0) }))"
    }

    /// The days part; `saysEveryDay` false leaves out "every day", for phrases that
    /// already say how often within the day.
    private func dayPhrase(saysEveryDay: Bool) -> String {
        // Every weekday is no restriction; when either field is enough, the day field is moot too.
        let allWeekdays = weekdays?.count == 7
        let days = allWeekdays && !requiresDayAndWeekday ? nil : days
        let weekdays = allWeekdays ? nil : weekdays
        let dayText = days.map { days in
            let items = spans(days, String.init)
            return switch (days.count, items.count) {
            case (1, _): "on day \(days[0]) of the month"
            case (_, ...6): "on days \(list(items)) of the month"
            default: "on days \(list(items))"
            }
        }
        let months = months?.count == 12 ? nil : months
        let weekdayText = weekdays.map { list(spans($0) { Self.weekdayNames[$0] + "s" }) }
        let monthText = months.map { "in \(list(spans($0) { Self.monthNames[$0 - 1] }))" }
        let when: String? =
            switch (dayText, weekdayText) {
            case (nil, nil): saysEveryDay ? "every day" : nil
            case (let day?, nil): day
            case (nil, let weekday?): weekday
            case (let day?, let weekday?): requiresDayAndWeekday ? "\(day), only on \(weekday)" : "\(day) or \(weekday)"
            }
        return [when, monthText].compactMap { $0 }.joined(separator: " ")
    }

    /// Names sorted values, writing a run of three or more as "first to last".
    private func spans(_ values: [Int], _ name: (Int) -> String) -> [String] {
        var runs: [ClosedRange<Int>] = []
        for value in values {
            if let last = runs.last, last.upperBound + 1 == value {
                runs[runs.count - 1] = last.lowerBound...value
            } else {
                runs.append(value...value)
            }
        }
        return runs.flatMap { run in
            run.count >= 3 ? ["\(name(run.lowerBound)) to \(name(run.upperBound))"] : run.map(name)
        }
    }

    private func list(_ items: [String]) -> String {
        let shown = items.count > 6 ? Array(items.prefix(5)) + ["\(items.count - 5) others"] : items
        guard shown.count > 1 else { return shown.first ?? "" }
        return shown.dropLast().joined(separator: ", ") + " and " + shown.last!
    }
}

extension CalendarSchedule {
    /// How often the schedule fires: every minute, hour, day, week, month or year.
    enum Period: Int, Comparable {
        case minute, hour, day, week, month, year

        /// The period's length, roughly for a month or a year, for comparing it with an interval.
        var seconds: Int {
            switch self {
            case .minute: 60
            case .hour: 3_600
            case .day: 86_400
            case .week: 604_800
            case .month: 2_592_000
            case .year: 31_536_000
            }
        }

        static func < (lhs: Period, rhs: Period) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// How often the schedule fires, set by its finest field left open: no minute fires every minute, a minute
    /// but no hour hourly, and so on, whatever months or days limit it to; `nil` for a schedule that never fires.
    /// Days of the month that either weekdays match too recur weekly.
    var period: Period? {
        guard !isEmpty else { return nil }
        if minutes == nil { return .minute }
        if hours == nil { return .hour }
        if !dayMatters, !someWeekdays { return .day }
        if someWeekdays, !dayMatters || !requiresDayAndWeekday { return .week }
        return someMonths ? .year : .month
    }

    /// Whether some weekdays are set, not every one.
    private var someWeekdays: Bool { weekdays != nil && weekdays?.count != 7 }

    /// Whether some months are set, not every one.
    private var someMonths: Bool { months != nil && months?.count != 12 }

    /// Whether the days of the month limit the schedule: not when every weekday is enough on its own.
    private var dayMatters: Bool { days != nil && (weekdays?.count != 7 || requiresDayAndWeekday) }

    /// How often the schedule fires, in a word: "Every minute", "Hourly", "Daily", "Weekly", "Monthly" or
    /// "Yearly"; `nil` for a schedule that never fires.
    public var frequency: String? {
        period.map {
            switch $0 {
            case .minute: "Every minute"
            case .hour: "Hourly"
            case .day: "Daily"
            case .week: "Weekly"
            case .month: "Monthly"
            case .year: "Yearly"
            }
        }
    }

    /// When the schedule fires, to go under ``frequency``: "At :15" for an hourly schedule, "At 09:00 and 21:00"
    /// for a daily one at set times, and the whole ``summary(_:)`` when days, weekdays or months limit it, or
    /// otherwise.
    ///
    /// - Parameter clock: How times read; 24-hour unless given.
    /// - Returns: The timing.
    public func timing(_ clock: ClockStyle = .twentyFourHour) -> String {
        guard !dayMatters, !someWeekdays, !someMonths else { return summary(clock) }
        switch (period, hours, minutes) {
        case (.hour?, _, let minutes?): return "At \(list(minutes.map { String(format: ":%02d", $0) }))"
        case (.day?, let hours?, let minutes?) where !isHourlyRange:
            return "At \(list(times(hours, minutes, clock)))"
        case (.minute?, nil, _): return "All day, every day"
        default: return summary(clock)
        }
    }

    /// Whether the schedule fires once an hour through three or more consecutive hours, which ``summary`` gives
    /// as a span.
    private var isHourlyRange: Bool {
        guard let hours, let minutes, let first = hours.first, let last = hours.last else { return false }
        return minutes.count == 1 && hours.count >= 3 && last - first == hours.count - 1
    }

    private static var fields: [WritableKeyPath<CalendarSchedule, [Int]?>] {
        [
            \.minutes, \.hours, \.days, \.weekdays, \.months,
        ]
    }

    /// The same firing times in as few schedules as possible, for describing them. Two schedules that differ
    /// in one field only become one with both values in that field, repeated until nothing merges, so thirty
    /// single-time launchd entries read as a few phrases.
    ///
    /// - Parameter schedules: Schedules in definition order.
    /// - Returns: Merged schedules, in order of first appearance.
    ///
    /// For example, day 2 at 12:00, day 2 at 17:00, day 3 at 12:00 and day 3 at 17:00 merge into
    /// "On days 2 and 3 of the month at 12:00 and 17:00".
    public static func merged(_ schedules: [CalendarSchedule]) -> [CalendarSchedule] {
        var result = schedules
        var changed = true
        while changed {
            changed = false
            for field in fields {
                var merged: [CalendarSchedule] = []
                for schedule in result {
                    if let index = merged.firstIndex(where: { $0.matches(schedule, except: field) }) {
                        merged[index][keyPath: field] = union(merged[index][keyPath: field], schedule[keyPath: field])
                        changed = true
                    } else {
                        merged.append(schedule)
                    }
                }
                result = merged
            }
        }
        return result
    }

    private func matches(_ other: CalendarSchedule, except field: WritableKeyPath<CalendarSchedule, [Int]?>) -> Bool {
        // When either of day and weekday is enough, a missing one means "only the other", not "every day",
        // so it can't absorb a value.
        if !requiresDayAndWeekday, self[keyPath: field] == nil || other[keyPath: field] == nil,
            let partner = Self.dayPartner(field), self[keyPath: partner] != nil
        {
            return false
        }
        var copy = other
        copy[keyPath: field] = self[keyPath: field]
        return copy == self
    }

    private static func dayPartner(
        _ field: WritableKeyPath<CalendarSchedule, [Int]?>
    ) -> WritableKeyPath<CalendarSchedule, [Int]?>? {
        switch field {
        case \.days: \.weekdays
        case \.weekdays: \.days
        default: nil
        }
    }

    /// A missing field already means every value, so it absorbs the other.
    private static func union(_ first: [Int]?, _ second: [Int]?) -> [Int]? {
        guard let first, let second else { return nil }
        return Array(Set(first + second)).sorted()
    }
}

extension String {
    /// A summary as it reads after the start of a sentence: its first letter in lower case, unless it starts with
    /// the name of a weekday or month, as "Mondays at 08:30" does.
    public var midSentence: String {
        let word = String(prefix { $0.isLetter })
        let names = CalendarSchedule.weekdayNames.flatMap { [$0, $0 + "s"] } + CalendarSchedule.monthNames
        return names.contains(word) ? self : prefix(1).lowercased() + dropFirst()
    }
}

extension Trigger {
    /// Plain-English summary of the trigger.
    ///
    /// - Parameter clock: How times read; 24-hour unless given.
    /// - Returns: The summary.
    public func summary(_ clock: ClockStyle = .twentyFourHour) -> String {
        switch self {
        case .calendar(let schedule): schedule.summary(clock)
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

extension Job {
    /// The title of each of ``logPaths``: "Output log" and "Error log" for separate standard output and error
    /// logs, else "Log".
    public var logTitles: [String] {
        logPaths.count == 2 ? ["Output log", "Error log"] : logPaths.map { _ in "Log" }
    }

    /// The calendar triggers merged into as few schedules as say the same thing, for describing them.
    public var describedCalendarSchedules: [CalendarSchedule] { CalendarSchedule.merged(calendarSchedules) }

    /// The triggers for describing: the merged calendar schedules in the first calendar trigger's place.
    public var describedTriggers: [Trigger] {
        var result: [Trigger] = []
        var placed = false
        for trigger in triggers {
            guard case .calendar = trigger else {
                result.append(trigger)
                continue
            }
            if !placed { result += describedCalendarSchedules.map(Trigger.calendar) }
            placed = true
        }
        return result
    }

    /// Every trigger in one sentence: "Every hour at :15 and when loaded". After the first trigger, starting at
    /// load is just "when loaded", since the job's kind already says whether that is login or boot.
    ///
    /// - Parameter clock: How times read; 24-hour unless given.
    /// - Returns: The sentence.
    public func startSummary(_ clock: ClockStyle = .twentyFourHour) -> String {
        let parts = describedTriggers.enumerated().map { index, trigger in
            guard index > 0 else { return trigger.summary(clock) }
            if trigger == .atLoad { return "when loaded" }
            return trigger.summary(clock).midSentence
        }
        guard let last = parts.last else { return "Never started on its own" }
        return parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The line under the job's name in a list: "tomorrow · from photo-archive". When it is due comes first, so
    /// cutting off a long line never hides it. A job with neither a due time nor a known origin says what
    /// starts it.
    ///
    /// - Parameters:
    ///   - due: When it runs next, such as "tomorrow"; `nil` for a job without a next run.
    ///   - clock: How times read; 24-hour unless given.
    /// - Returns: The line.
    public func rowDetail(due: String? = nil, clock: ClockStyle = .twentyFourHour) -> String {
        let parts = [due, origin.map { "from \($0)" }].compactMap { $0 }
        return parts.isEmpty ? startSummary(clock).midSentence : parts.joined(separator: " · ")
    }
}
