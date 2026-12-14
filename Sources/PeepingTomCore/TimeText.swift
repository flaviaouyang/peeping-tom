import Foundation

/// Short time labels for the popover, on a 24-hour or 12-hour clock.
public enum TimeText {
    /// When a firing happens, as short as stays unambiguous: "09:00" (or "9:00AM") today, "Tue 09:00"
    /// within a week, "Mar 1" beyond, "Jan 5, 2028" from 300 days out. With `withTime`, a date a week or more
    /// out keeps its time: "Mar 1, 06:30", "Jan 5 2028, 00:00".
    ///
    /// - Parameters:
    ///   - date: The firing.
    ///   - now: The current moment.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read; 24-hour unless given.
    ///   - withTime: Whether a date a week or more out keeps its time of day.
    /// - Returns: The label.
    public static func clock(
        _ date: Date, now: Date, calendar: Calendar, style: ClockStyle = .twentyFourHour, withTime: Bool = false
    ) -> String {
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        let format =
            switch days {
            case 0: style.timeFormat
            case 1..<7: "EEE \(style.timeFormat)"
            case 7..<300: withTime ? "MMM d, \(style.timeFormat)" : "MMM d"
            default: withTime ? "MMM d yyyy, \(style.timeFormat)" : "MMM d, yyyy"
            }
        return formatter(format, calendar: calendar).string(from: date)
    }

    /// A firing's labels for a list row, short enough for its narrow time column: "09:00" (or "9:00AM") with
    /// "in 8 min" today, "02:30" with "tomorrow" for tomorrow (unless within the hour), the weekday within a week,
    /// "Mar 1" within 300 days and the year beyond.
    ///
    /// - Parameters:
    ///   - date: The firing.
    ///   - now: The current moment.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read; 24-hour unless given.
    /// - Returns: The time column's label and the relative label.
    public static func row(
        _ date: Date, now: Date, calendar: Calendar, style: ClockStyle = .twentyFourHour
    ) -> (when: String, relative: String) {
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        let relative = relative(date, now: now)
        switch days {
        case 0: return (formatter(style.timeFormat, calendar: calendar).string(from: date), relative)
        case 1:
            let soon = date.timeIntervalSince(now) < 3_600
            return (formatter(style.timeFormat, calendar: calendar).string(from: date), soon ? relative : "tomorrow")
        case 2..<7: return (formatter("EEE", calendar: calendar).string(from: date), relative)
        case 7..<300: return (formatter("MMM d", calendar: calendar).string(from: date), relative)
        default: return (formatter("yyyy", calendar: calendar).string(from: date), relative)
        }
    }

    /// How far off a firing is, rounded to the nearest unit: "now", "in 8 min", "in 3 h",
    /// "in 12 days".
    ///
    /// - Parameters:
    ///   - date: The firing.
    ///   - now: The current moment.
    /// - Returns: The label.
    public static func relative(_ date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        switch minutes {
        case ..<1: return "now"
        case 1..<60: return "in \(minutes) min"
        case 60..<1_410: return "in \(Int((Double(minutes) / 60).rounded())) h"
        default:
            let days = Int((Double(minutes) / 1_440).rounded())
            return days == 1 ? "in 1 day" : "in \(days) days"
        }
    }

    /// How far off a firing is, to the minute within a day: "now", "in 23 min", "in 1 h 23 min",
    /// "in 2 h", then whole days as ``relative(_:now:)`` gives them.
    ///
    /// - Parameters:
    ///   - date: The firing.
    ///   - now: The current moment.
    /// - Returns: The label.
    public static func relativeExact(_ date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        guard (60..<1_440).contains(minutes) else { return relative(date, now: now) }
        let (hours, rest) = minutes.quotientAndRemainder(dividingBy: 60)
        return rest == 0 ? "in \(hours) h" : "in \(hours) h \(rest) min"
    }

    /// Short form of an interval for the time column: "10 min", "1 h", "1 d", "90 s".
    ///
    /// - Parameter seconds: The interval.
    /// - Returns: The label.
    public static func interval(_ seconds: Int) -> String {
        let units = [(86_400, "d"), (3_600, "h"), (60, "min"), (1, "s")]
        let (size, name) = units.first { seconds % $0.0 == 0 } ?? (1, "s")
        return "\(seconds / size) \(name)"
    }

    private static func formatter(_ format: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}
