import Foundation

/// A day of the week, numbered as the Gregorian calendar numbers it and listed from Monday.
public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1
}

/// A wall-clock time, to the minute.
public struct TimeOfDay: Hashable, Codable, Sendable {
    /// The hour, 0 to 23.
    public let hour: Int
    /// The minute, 0 to 59.
    public let minute: Int

    /// Creates a time; values out of range are moved to the nearest one in range.
    ///
    /// - Parameters:
    ///   - hour: The hour, 0 to 23.
    ///   - minute: The minute, 0 to 59.
    public init(hour: Int, minute: Int = 0) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// Decodes a saved time, refusing one out of range, so that damaged preferences read as none.
    ///
    /// - Parameter decoder: Where to decode from.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let hour = try values.decode(Int.self, forKey: .hour)
        guard 0...23 ~= hour else {
            throw DecodingError.dataCorruptedError(forKey: .hour, in: values, debugDescription: "Hour out of range")
        }
        let minute = try values.decode(Int.self, forKey: .minute)
        guard 0...59 ~= minute else {
            throw DecodingError.dataCorruptedError(
                forKey: .minute, in: values, debugDescription: "Minute out of range")
        }
        self.init(hour: hour, minute: minute)
    }

    fileprivate var minutesAfterMidnight: Int { hour * 60 + minute }
}

/// The days and times on which to stay awake.
///
/// A window starts on a chosen day at `from` and ends at `to`, on the following day when `to` is the earlier
/// time. Equal times make no window. Dates are Gregorian. A time that a clock change skips counts as the
/// moment of the change, and a time that it repeats counts at its first occurrence.
public struct KeepAwakeSchedule: Hashable, Codable, Sendable {
    /// The days on which a window starts.
    public var days: Set<Weekday>
    /// When a window starts.
    public var from: TimeOfDay
    /// When a window ends.
    public var to: TimeOfDay

    /// Creates a schedule.
    ///
    /// - Parameters:
    ///   - days: The days on which a window starts; Monday to Friday unless given.
    ///   - from: When a window starts; 08:00 unless given.
    ///   - to: When a window ends; 18:00 unless given.
    public init(
        days: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday],
        from: TimeOfDay = TimeOfDay(hour: 8),
        to: TimeOfDay = TimeOfDay(hour: 18)
    ) {
        self.days = days
        self.from = from
        self.to = to
    }

    /// Whether a window ends on the day after it starts, which an end earlier than the start means.
    public var endsNextDay: Bool { to.minutesAfterMidnight < from.minutesAfterMidnight }

    /// Whether a moment falls inside a window, its start included and its end excluded.
    ///
    /// - Parameters:
    ///   - date: The moment.
    ///   - calendar: Supplies the time zone; dates are evaluated in the Gregorian calendar.
    /// - Returns: Whether the schedule is active.
    public func isActive(at date: Date, calendar: Calendar) -> Bool {
        windows(around: date, days: -1...0, zone: calendar.timeZone).contains { $0.start <= date && date < $0.end }
    }

    /// The next moment the schedule turns active or inactive.
    ///
    /// - Parameters:
    ///   - now: The moment to search from.
    ///   - calendar: Supplies the time zone; dates are evaluated in the Gregorian calendar.
    /// - Returns: The first change strictly after `now`, or `nil` if the schedule is never active.
    public func nextTransition(after now: Date, calendar: Calendar) -> Date? {
        let isActiveNow = isActive(at: now, calendar: calendar)
        // Two weeks and a day: a clock change can swallow a whole weekly window.
        return windows(around: now, days: -1...15, zone: calendar.timeZone)
            .flatMap { [$0.start, $0.end] }
            .filter { $0 > now }
            .sorted()
            .first { isActive(at: $0, calendar: calendar) != isActiveNow }
    }

    /// The windows that start on the chosen days among those counted from the local date of `date`.
    private func windows(around date: Date, days offsets: ClosedRange<Int>, zone: TimeZone) -> [DateInterval] {
        guard from != to else { return [] }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        // Days are counted in GMT, where no clock change can shift or skip one.
        var gmt = Calendar(identifier: .gregorian)
        gmt.timeZone = .gmt
        guard let today = gmt.date(from: local.dateComponents([.year, .month, .day], from: date)) else { return [] }
        let daysToEnd = endsNextDay ? 1 : 0

        return offsets.compactMap { offset in
            guard let day = gmt.date(byAdding: .day, value: offset, to: today),
                let weekday = Weekday(rawValue: gmt.component(.weekday, from: day)), days.contains(weekday),
                let lastDay = gmt.date(byAdding: .day, value: daysToEnd, to: day),
                let start = Self.instant(of: from, on: day, gmt: gmt, zone: zone),
                let end = Self.instant(of: to, on: lastDay, gmt: gmt, zone: zone),
                start < end
            else { return nil }
            return DateInterval(start: start, end: end)
        }
    }

    /// The moment a zone's clocks read `time` on the day that begins at `day` in GMT.
    private static func instant(of time: TimeOfDay, on day: Date, gmt: Calendar, zone: TimeZone) -> Date? {
        guard let wall = gmt.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) else { return nil }
        let probe: TimeInterval = 86_400
        let before = zone.secondsFromGMT(for: wall.addingTimeInterval(-probe))
        let after = zone.secondsFromGMT(for: wall.addingTimeInterval(probe))
        let occurrences = [before, after].compactMap { offset -> Date? in
            let candidate = wall.addingTimeInterval(TimeInterval(-offset))
            return zone.secondsFromGMT(for: candidate) == offset ? candidate : nil
        }
        // No occurrence means the clocks jumped over this time.
        return occurrences.min()
            ?? zone.nextDaylightSavingTimeTransition(after: wall.addingTimeInterval(TimeInterval(-max(before, after))))
    }
}

/// An app the user chose to stay awake for.
public struct KeepAwakeApp: Hashable, Codable, Sendable {
    /// What identifies the app.
    public var bundleIdentifier: String
    /// The name to show when the app itself can't be asked.
    public var name: String

    /// Creates a chosen app.
    ///
    /// - Parameters:
    ///   - bundleIdentifier: What identifies the app.
    ///   - name: The name to fall back on.
    public init(bundleIdentifier: String, name: String) {
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

/// One reason the Mac is being kept awake, listed from the one the footer names first.
public enum KeepAwakeHold: Equatable, Sendable {
    /// A chosen app is open.
    case app(name: String)
    /// The schedule is inside a window that ends at this time.
    case schedule(to: TimeOfDay)
    /// The user turned it on by hand.
    case manual
}

/// What the user asked to stay awake for. Everything is off until they turn it on.
public struct KeepAwakeRules: Equatable, Codable, Sendable {
    /// "Until I turn it off".
    public var isManualOn: Bool
    /// "While chosen apps are open".
    public var isAppsOn: Bool
    /// The chosen apps, one for each bundle identifier.
    public var apps: [KeepAwakeApp] {
        didSet { apps = Self.unique(apps) }
    }
    /// "On a schedule".
    public var isScheduleOn: Bool
    /// The days and times of the schedule.
    public var schedule: KeepAwakeSchedule
    /// Whether the display may still sleep while the Mac is kept awake.
    public var letsDisplaySleep: Bool

    private static let key = "keepAwake"

    /// Creates rules.
    ///
    /// - Parameters:
    ///   - isManualOn: Whether to stay awake until turned off.
    ///   - isAppsOn: Whether to stay awake while chosen apps are open.
    ///   - apps: The chosen apps; only the first of each bundle identifier is kept.
    ///   - isScheduleOn: Whether to stay awake on the schedule.
    ///   - schedule: The days and times.
    ///   - letsDisplaySleep: Whether the display may still sleep meanwhile.
    public init(
        isManualOn: Bool = false,
        isAppsOn: Bool = false,
        apps: [KeepAwakeApp] = [],
        isScheduleOn: Bool = false,
        schedule: KeepAwakeSchedule = KeepAwakeSchedule(),
        letsDisplaySleep: Bool = true
    ) {
        self.isManualOn = isManualOn
        self.isAppsOn = isAppsOn
        self.apps = Self.unique(apps)
        self.isScheduleOn = isScheduleOn
        self.schedule = schedule
        self.letsDisplaySleep = letsDisplaySleep
    }

    /// Reads the saved rules; everything is off if there are none or they can't be read.
    ///
    /// - Parameter defaults: Where they were saved.
    public init(defaults: UserDefaults) {
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
        self = saved ?? KeepAwakeRules()
    }

    /// Saves the rules for later launches.
    ///
    /// - Parameter defaults: Where to save them.
    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// Every reason to stay awake at a moment: each open chosen app in the order chosen, then the schedule,
    /// then the switch turned on by hand. The Mac stays awake while there is at least one.
    ///
    /// - Parameters:
    ///   - runningBundleIDs: The bundle identifiers of the apps that are open.
    ///   - now: The moment.
    ///   - calendar: Supplies the time zone for the schedule.
    /// - Returns: The holds, empty when the Mac may sleep.
    public func holds(runningBundleIDs: Set<String>, now: Date, calendar: Calendar) -> [KeepAwakeHold] {
        var holds: [KeepAwakeHold] = []
        if isAppsOn {
            holds = apps.filter { runningBundleIDs.contains($0.bundleIdentifier) }.map { .app(name: $0.name) }
        }
        if isScheduleOn, schedule.isActive(at: now, calendar: calendar) {
            holds.append(.schedule(to: schedule.to))
        }
        if isManualOn {
            holds.append(.manual)
        }
        return holds
    }

    /// Switches off the ways that are holding the Mac awake at a moment. The others stay as they are, and so do
    /// the chosen apps and the schedule's days and times.
    ///
    /// - Parameters:
    ///   - runningBundleIDs: The bundle identifiers of the apps that are open.
    ///   - now: The moment.
    ///   - calendar: Supplies the time zone for the schedule.
    public mutating func turnOffActive(runningBundleIDs: Set<String>, now: Date, calendar: Calendar) {
        for hold in holds(runningBundleIDs: runningBundleIDs, now: now, calendar: calendar) {
            switch hold {
            case .app: isAppsOn = false
            case .schedule: isScheduleOn = false
            case .manual: isManualOn = false
            }
        }
    }

    private static func unique(_ apps: [KeepAwakeApp]) -> [KeepAwakeApp] {
        var seen: Set<String> = []
        return apps.filter { seen.insert($0.bundleIdentifier).inserted }
    }

    /// Decodes through the memberwise initializer, so saved apps are deduplicated too. Rules saved before the display
    /// had a choice let it sleep.
    ///
    /// - Parameter decoder: Where to decode from.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            isManualOn: try values.decode(Bool.self, forKey: .isManualOn),
            isAppsOn: try values.decode(Bool.self, forKey: .isAppsOn),
            apps: try values.decode([KeepAwakeApp].self, forKey: .apps),
            isScheduleOn: try values.decode(Bool.self, forKey: .isScheduleOn),
            schedule: try values.decode(KeepAwakeSchedule.self, forKey: .schedule),
            letsDisplaySleep: try values.decodeIfPresent(Bool.self, forKey: .letsDisplaySleep) ?? true)
    }
}
