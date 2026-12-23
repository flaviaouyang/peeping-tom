import Foundation

extension TimeOfDay {
    /// Reads a time as typed: "18:00", "18.00", "1800", "18", "6:00PM", "6 pm" or "6 p.m.".
    ///
    /// On a 12-hour clock an hour from 1 to 12 without AM or PM stays in the half of the day it replaces, so
    /// changing "6:00PM" to "7:00" gives 7:00PM.
    ///
    /// - Parameters:
    ///   - text: What was typed.
    ///   - style: How times read.
    ///   - current: The time being replaced.
    /// - Returns: The time, or `nil` if the text isn't one.
    public init?(_ text: String, style: ClockStyle, replacing current: TimeOfDay) {
        let typed = text.lowercased().filter { !$0.isWhitespace }
        guard let match = typed.wholeMatch(of: /(\d{1,2})(?:[:.]?(\d{2}))?(?:([ap])(?:\.?m\.?)?)?/),
            let hour = Int(match.1), let minute = Int(match.2 ?? "0"), minute < 60
        else { return nil }
        let isAfternoon: Bool
        if let half = match.3 {
            guard (1...12).contains(hour) else { return nil }
            isAfternoon = half == "p"
        } else if style == .twelveHour, (1...12).contains(hour) {
            isAfternoon = current.hour >= 12
        } else {
            guard hour < 24 else { return nil }
            self.init(hour: hour, minute: minute)
            return
        }
        self.init(hour: hour % 12 + (isAfternoon ? 12 : 0), minute: minute)
    }
}

extension ClockStyle {
    /// A time of day: "18:00" or "6:00PM".
    ///
    /// - Parameter time: The time.
    /// - Returns: The label.
    public func time(_ time: TimeOfDay) -> String { self.time(hour: time.hour, minute: time.minute) }
}

extension Weekday {
    /// The day's name: "Monday".
    public var name: String {
        switch self {
        case .monday: "Monday"
        case .tuesday: "Tuesday"
        case .wednesday: "Wednesday"
        case .thursday: "Thursday"
        case .friday: "Friday"
        case .saturday: "Saturday"
        case .sunday: "Sunday"
        }
    }

    /// The day's name in three letters: "Mon".
    public var shortName: String { String(name.prefix(3)) }
}

extension KeepAwakeSchedule {
    /// Chooses a day, or leaves it out if it was chosen.
    ///
    /// - Parameter day: The day.
    public mutating func toggle(_ day: Weekday) { days.formSymmetricDifference([day]) }
}
