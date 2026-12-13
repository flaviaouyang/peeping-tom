import Foundation

/// Wall-clock firing times in the shared model of launchd's `StartCalendarInterval` and cron.
///
/// A `nil` field is a wildcard. As in cron(5) and launchd.plist(5), when both `days` and
/// `weekdays` are set, a date matches if either one matches.
public struct CalendarSchedule: Hashable, Sendable {
    /// Minutes 0-59, or `nil` for every minute.
    public var minutes: [Int]?
    /// Hours 0-23, or `nil` for every hour.
    public var hours: [Int]?
    /// Days of the month 1-31, or `nil` for every day.
    public var days: [Int]?
    /// Weekdays 0-6 with Sunday as 0, or `nil` for every weekday.
    public var weekdays: [Int]?
    /// Months 1-12, or `nil` for every month.
    public var months: [Int]?

    private static let daysToSearch = 366 * 8 + 1

    /// Creates a schedule; values are sorted and deduplicated, Sunday 7 becomes 0 and
    /// out-of-range values are dropped, so a field left empty never matches.
    ///
    /// - Parameters:
    ///   - minutes: Minutes 0-59, or `nil` for any.
    ///   - hours: Hours 0-23, or `nil` for any.
    ///   - days: Days of the month 1-31, or `nil` for any.
    ///   - weekdays: Weekdays 0-7 with Sunday as 0 or 7, or `nil` for any.
    ///   - months: Months 1-12, or `nil` for any.
    public init(
        minutes: [Int]? = nil,
        hours: [Int]? = nil,
        days: [Int]? = nil,
        weekdays: [Int]? = nil,
        months: [Int]? = nil
    ) {
        self.minutes = minutes.map { Self.normalized($0, 0...59) }
        self.hours = hours.map { Self.normalized($0, 0...23) }
        self.days = days.map { Self.normalized($0, 1...31) }
        self.weekdays = weekdays.map { Self.normalized($0.map { $0 == 7 ? 0 : $0 }, 0...6) }
        self.months = months.map { Self.normalized($0, 1...12) }
    }

    /// Whether some field has no valid value, so the schedule never fires.
    public var isEmpty: Bool {
        [minutes, hours, days, weekdays, months].contains { $0?.isEmpty == true }
    }

    private static func normalized(_ values: [Int], _ range: ClosedRange<Int>) -> [Int] {
        Array(Set(values.filter(range.contains))).sorted()
    }

    /// First firing strictly after `date`, at minute resolution.
    ///
    /// Times skipped by a daylight saving change do not fire. Searches eight years ahead,
    /// enough for any valid date including Feb 29.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - calendar: Calendar and time zone to evaluate in.
    /// - Returns: The next firing, or `nil` if the schedule can never fire.
    public func nextFire(after date: Date, in calendar: Calendar) -> Date? {
        guard !isEmpty else { return nil }
        let floored = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard let flooredDate = calendar.date(from: floored),
            let start = calendar.date(byAdding: .minute, value: 1, to: flooredDate)
        else { return nil }
        let first = calendar.dateComponents([.hour, .minute], from: start)
        let hourValues = hours ?? Array(0...23)
        let minuteValues = minutes ?? Array(0...59)
        var day = calendar.startOfDay(for: start)
        var isFirstDay = true
        for _ in 0..<Self.daysToSearch {
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            if let month = parts.month, months?.contains(month) == false {
                guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: day),
                    let monthStart = calendar.dateInterval(of: .month, for: nextMonth)?.start
                else { return nil }
                day = monthStart
                isFirstDay = false
                continue
            }
            if matchesDay(day: parts.day ?? 0, weekday: (parts.weekday ?? 1) - 1) {
                for hour in hourValues where !isFirstDay || hour >= first.hour ?? 0 {
                    let onFirstHour = isFirstDay && hour == first.hour
                    for minute in minuteValues where !onFirstHour || minute >= first.minute ?? 0 {
                        var wanted = parts
                        wanted.weekday = nil
                        wanted.hour = hour
                        wanted.minute = minute
                        guard let candidate = calendar.date(from: wanted) else { continue }
                        let got = calendar.dateComponents([.day, .hour, .minute], from: candidate)
                        if got.day == parts.day, got.hour == hour, got.minute == minute {
                            return candidate
                        }
                    }
                }
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = nextDay
            isFirstDay = false
        }
        return nil
    }

    /// Every firing inside `interval`, start inclusive, end exclusive.
    ///
    /// - Parameters:
    ///   - interval: The window to list firings in.
    ///   - calendar: Calendar and time zone to evaluate in.
    ///   - limit: Most firings to return, so an every-minute job stays cheap.
    /// - Returns: Firings in ascending order.
    public func fires(in interval: DateInterval, calendar: Calendar, limit: Int = 1_440) -> [Date] {
        var found: [Date] = []
        var cursor = interval.start.addingTimeInterval(-1)
        while found.count < limit, let next = nextFire(after: cursor, in: calendar), next < interval.end {
            found.append(next)
            cursor = next
        }
        return found
    }

    private func matchesDay(day: Int, weekday: Int) -> Bool {
        switch (days, weekdays) {
        case (nil, nil): true
        case (let days?, nil): days.contains(day)
        case (nil, let weekdays?): weekdays.contains(weekday)
        case (let days?, let weekdays?): days.contains(day) || weekdays.contains(weekday)
        }
    }
}
