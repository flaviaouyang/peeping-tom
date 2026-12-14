import Foundation

/// Whether times read on a 24-hour clock ("17:05") or a 12-hour one ("5:05PM"), as the Mac's clock does.
public enum ClockStyle: Sendable {
    case twentyFourHour
    case twelveHour

    /// The style the Mac's current settings ask for, from "24-hour time" in System Settings and the region.
    public static var current: ClockStyle { ClockStyle(hourCycle: Locale.current.hourCycle) }

    /// The style for a locale's hour cycle: 12-hour for the cycles that run 0 to 11 or 1 to 12.
    ///
    /// - Parameter hourCycle: The locale's hour cycle.
    public init(hourCycle: Locale.HourCycle) {
        switch hourCycle {
        case .zeroToEleven, .oneToTwelve: self = .twelveHour
        default: self = .twentyFourHour
        }
    }

    /// The hour and minute part of a date format: "HH:mm" or "h:mma".
    public var timeFormat: String {
        switch self {
        case .twentyFourHour: "HH:mm"
        case .twelveHour: "h:mma"
        }
    }

    /// A time of day: "09:05" or "9:05AM", "00:00" or "12:00AM".
    ///
    /// - Parameters:
    ///   - hour: The hour, 0 to 23.
    ///   - minute: The minute, 0 to 59.
    /// - Returns: The label.
    public func time(hour: Int, minute: Int) -> String {
        switch self {
        case .twentyFourHour: String(format: "%02d:%02d", hour, minute)
        case .twelveHour: String(format: "%d:%02d%@", Self.twelveHour(hour), minute, Self.meridiem(hour))
        }
    }

    /// An hour on its own: "09" or "9AM".
    ///
    /// - Parameter hour: The hour, 0 to 23.
    /// - Returns: The label.
    public func hour(_ hour: Int) -> String {
        switch self {
        case .twentyFourHour: String(format: "%02d", hour)
        case .twelveHour: "\(Self.twelveHour(hour))\(Self.meridiem(hour))"
        }
    }

    private static func twelveHour(_ hour: Int) -> Int { hour % 12 == 0 ? 12 : hour % 12 }

    private static func meridiem(_ hour: Int) -> String { hour < 12 ? "AM" : "PM" }
}
