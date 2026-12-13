import Foundation

/// Short 24-hour time labels for the popover.
public enum TimeText {
    /// When a firing happens, as short as stays unambiguous: "09:00" today, "Tue 09:00"
    /// within a week, "Mar 1" beyond.
    ///
    /// - Parameters:
    ///   - date: The firing.
    ///   - now: The current moment.
    ///   - calendar: Supplies the time zone.
    /// - Returns: The label.
    public static func clock(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        let format =
            switch days {
            case 0: "HH:mm"
            case 1..<7: "EEE HH:mm"
            default: "MMM d"
            }
        return formatter(format, calendar: calendar).string(from: date)
    }

    /// How far off a firing is: "now", "in 8 min", "in 3 h", "in 12 days".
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
        case 60..<1_440: return "in \(minutes / 60) h"
        default:
            let days = minutes / 1_440
            return days == 1 ? "in 1 day" : "in \(days) days"
        }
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
