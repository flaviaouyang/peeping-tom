import Foundation

/// Wall-clock firing times in the shared model of launchd's `StartCalendarInterval` and cron.
///
/// A `nil` field is a wildcard. As in cron(5) and launchd.plist(5), when both `days` and
/// `weekdays` are set, a date matches if either one matches, unless
/// `requiresDayAndWeekday` is set (cron, when one of the two fields starts with `*`).
/// Dates are always Gregorian, as launchd and cron use.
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
    /// Whether a date must match both `days` and `weekdays` when both are set.
    public var requiresDayAndWeekday: Bool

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
    ///   - requiresDayAndWeekday: Whether both `days` and `weekdays` must match.
    public init(
        minutes: [Int]? = nil,
        hours: [Int]? = nil,
        days: [Int]? = nil,
        weekdays: [Int]? = nil,
        months: [Int]? = nil,
        requiresDayAndWeekday: Bool = false
    ) {
        self.requiresDayAndWeekday = requiresDayAndWeekday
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
    /// Times skipped by a daylight saving change do not fire; a time repeated by one fires
    /// once, at its first occurrence, unless the search starts inside the repeat. Searches
    /// eight years ahead, enough for any valid date including Feb 29.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - calendar: Supplies the time zone; dates are evaluated in the Gregorian calendar.
    /// - Returns: The next firing, or `nil` if the schedule can never fire.
    public func nextFire(after date: Date, in calendar: Calendar) -> Date? {
        guard !isEmpty else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let minute = 60.0
        let start = Date(
            timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / minute).rounded(.down) * minute
                + minute
        )
        let first = gregorian.dateComponents([.hour, .minute], from: start)
        let hourValues = hours ?? Array(0...23)
        let minuteValues = minutes ?? Array(0...59)
        var day = gregorian.startOfDay(for: start)
        var isFirstDay = true
        for _ in 0..<Self.daysToSearch {
            let parts = gregorian.dateComponents([.year, .month, .day, .weekday], from: day)
            if let month = parts.month, months?.contains(month) == false {
                guard let nextMonth = gregorian.date(byAdding: .month, value: 1, to: day),
                    let monthStart = gregorian.dateInterval(of: .month, for: nextMonth)?.start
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
                        if let found = Self.resolve(wanted, notBefore: start, in: gregorian) {
                            return found
                        }
                    }
                }
            }
            guard let nextDay = gregorian.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = nextDay
            isFirstDay = false
        }
        return nil
    }

    /// The occurrence of a wall-clock time at or after `start`, or `nil` if the time does
    /// not exist that day or has passed.
    private static func resolve(_ wanted: DateComponents, notBefore start: Date, in calendar: Calendar) -> Date? {
        guard let first = calendar.date(from: wanted) else { return nil }
        let zone = calendar.timeZone
        let repeatShift = zone.secondsFromGMT(for: first) - zone.secondsFromGMT(for: first.addingTimeInterval(7_200))
        let occurrences = repeatShift > 0 ? [first, first.addingTimeInterval(TimeInterval(repeatShift))] : [first]
        return occurrences.first { candidate in
            let got = calendar.dateComponents([.day, .hour, .minute], from: candidate)
            return candidate >= start && got.day == wanted.day && got.hour == wanted.hour && got.minute == wanted.minute
        }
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
        case (let days?, let weekdays?):
            requiresDayAndWeekday
                ? days.contains(day) && weekdays.contains(weekday) : days.contains(day) || weekdays.contains(weekday)
        }
    }
}
