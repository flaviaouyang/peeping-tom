import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct KeepAwakeTests {
    private let toronto: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()

    private let exporter = KeepAwakeApp(bundleIdentifier: "com.example.video-exporter", name: "Video Exporter")
    private let backup = KeepAwakeApp(bundleIdentifier: "com.example.photo-backup", name: "Photo Backup")

    /// A December 2026 moment; the 14th is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        toronto.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func utc(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func schedule(
        _ days: Set<Weekday>, _ from: (Int, Int), _ to: (Int, Int)
    ) -> KeepAwakeSchedule {
        KeepAwakeSchedule(
            days: days, from: TimeOfDay(hour: from.0, minute: from.1), to: TimeOfDay(hour: to.0, minute: to.1))
    }

    private func holds(_ rules: KeepAwakeRules, running: [KeepAwakeApp] = [], at now: Date) -> [KeepAwakeHold] {
        rules.holds(runningBundleIDs: Set(running.map(\.bundleIdentifier)), now: now, calendar: toronto)
    }

    private func isActive(_ schedule: KeepAwakeSchedule, _ date: Date) -> Bool {
        schedule.isActive(at: date, calendar: toronto)
    }

    private func next(_ schedule: KeepAwakeSchedule, _ date: Date) -> Date? {
        schedule.nextTransition(after: date, calendar: toronto)
    }

    @Test func everythingIsOffByDefault() {
        let rules = KeepAwakeRules()
        #expect(!rules.isManualOn && !rules.isAppsOn && !rules.isScheduleOn)
        #expect(rules.apps.isEmpty)
        #expect(rules.schedule == schedule([.monday, .tuesday, .wednesday, .thursday, .friday], (8, 0), (18, 0)))
        #expect(holds(rules, running: [exporter], at: date(14, 9)).isEmpty)
    }

    @Test func theManualSwitchHolds() {
        #expect(holds(KeepAwakeRules(isManualOn: true), at: date(19, 3)) == [.manual])
    }

    @Test func chosenAppsHoldWhileOpen() {
        var rules = KeepAwakeRules(isAppsOn: true, apps: [exporter, backup])
        let other = KeepAwakeApp(bundleIdentifier: "com.example.other", name: "Other")
        #expect(holds(rules, running: [other], at: date(14, 9)).isEmpty)
        #expect(holds(rules, running: [backup], at: date(14, 9)) == [.app(name: "Photo Backup")])
        #expect(
            holds(rules, running: [backup, exporter], at: date(14, 9))
                == [.app(name: "Video Exporter"), .app(name: "Photo Backup")])
        rules.isAppsOn = false
        #expect(holds(rules, running: [exporter], at: date(14, 9)).isEmpty)
    }

    @Test func eachAppIsChosenOnce() {
        let renamed = KeepAwakeApp(bundleIdentifier: exporter.bundleIdentifier, name: "Renamed")
        var rules = KeepAwakeRules(apps: [exporter, renamed])
        #expect(rules.apps == [exporter])
        rules.apps += [backup, renamed]
        #expect(rules.apps == [exporter, backup])
    }

    @Test func aSameDayWindowIncludesItsStartAndNotItsEnd() {
        let office = schedule([.monday], (8, 0), (18, 0))
        #expect(!isActive(office, date(14, 7, 59)))
        #expect(isActive(office, date(14, 8)))
        #expect(isActive(office, date(14, 17, 59)))
        #expect(!isActive(office, date(14, 18)))
        #expect(!isActive(office, date(15, 9)))
    }

    @Test func aWindowPastMidnightBelongsToTheDayItStarts() {
        let night = schedule([.monday], (22, 0), (6, 0))
        #expect(!isActive(night, date(14, 2)))
        #expect(!isActive(night, date(14, 21, 59)))
        #expect(isActive(night, date(14, 22)))
        #expect(isActive(night, date(15, 0)))
        #expect(isActive(night, date(15, 5, 59)))
        #expect(!isActive(night, date(15, 6)))
        #expect(!isActive(night, date(15, 22)))

        let sunday = schedule([.sunday], (22, 0), (6, 0))
        #expect(isActive(sunday, date(20, 23)))
        #expect(isActive(sunday, date(21, 5)))
        #expect(!isActive(sunday, date(21, 6)))
    }

    @Test func equalTimesOrNoDaysAreNeverActive() {
        for never in [schedule([.monday], (8, 0), (8, 0)), schedule([], (8, 0), (18, 0))] {
            #expect(!isActive(never, date(14, 8)))
            #expect(next(never, date(14, 7)) == nil)
        }
    }

    @Test func theNextTransitionFlipsTheSchedule() {
        let office = schedule([.monday], (8, 0), (18, 0))
        #expect(next(office, date(14, 7)) == date(14, 8))
        #expect(next(office, date(14, 8)) == date(14, 18))
        #expect(next(office, date(14, 18)) == date(21, 8))

        let night = schedule([.monday], (22, 0), (6, 0))
        #expect(next(night, date(14, 9)) == date(14, 22))
        #expect(next(night, date(14, 23)) == date(15, 6))
        #expect(next(night, date(15, 6)) == date(21, 22))
    }

    // Toronto's clocks go from 02:00 to 03:00 on Sunday, March 14, 2027, which is 07:00 UTC.
    @Test func aSkippedTimeCountsAsTheMomentTheClocksChange() {
        let change = utc("2027-03-14T07:00:00Z")
        let starting = schedule([.sunday], (2, 30), (4, 0))
        #expect(!isActive(starting, change.addingTimeInterval(-1)))
        #expect(isActive(starting, change))
        #expect(next(starting, utc("2027-03-14T05:00:00Z")) == change)
        #expect(next(starting, change) == utc("2027-03-14T08:00:00Z"))

        let ending = schedule([.sunday], (1, 0), (2, 30))
        #expect(next(ending, utc("2027-03-14T06:00:00Z")) == change)

        let skippedWhole = schedule([.sunday], (2, 10), (2, 40))
        #expect(!isActive(skippedWhole, change))
        #expect(next(skippedWhole, utc("2027-03-14T05:00:00Z")) == utc("2027-03-21T06:10:00Z"))

        let across = schedule([.saturday], (22, 0), (6, 0))
        #expect(next(across, utc("2027-03-14T04:00:00Z")) == utc("2027-03-14T10:00:00Z"))
    }

    @Test func aWindowSwallowedByTheClockChangeLeavesTheNextWeeks() {
        let swallowed = schedule([.sunday], (2, 10), (2, 30))
        // Friday, two days before the clocks jump.
        #expect(next(swallowed, utc("2027-03-12T17:00:00Z")) == utc("2027-03-21T06:10:00Z"))
    }

    // Toronto's clocks go from 02:00 back to 01:00 on Sunday, November 1, 2026, which is 06:00 UTC.
    @Test func aRepeatedTimeCountsAtItsFirstOccurrence() {
        let inside = schedule([.sunday], (1, 0), (1, 30))
        #expect(isActive(inside, utc("2026-11-01T05:15:00Z")))
        #expect(!isActive(inside, utc("2026-11-01T06:15:00Z")))
        #expect(next(inside, utc("2026-11-01T05:15:00Z")) == utc("2026-11-01T05:30:00Z"))
        #expect(next(inside, utc("2026-11-01T05:30:00Z")) == utc("2026-11-08T06:00:00Z"))

        let through = schedule([.sunday], (1, 30), (3, 0))
        #expect(isActive(through, utc("2026-11-01T06:15:00Z")))
        #expect(next(through, utc("2026-11-01T05:30:00Z")) == utc("2026-11-01T08:00:00Z"))
    }

    @Test func theTimeZoneAndCalendarSuppliedDecideTheClock() {
        var tokyo = Calendar(identifier: .buddhist)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let office = schedule([.monday], (8, 0), (18, 0))
        #expect(office.isActive(at: utc("2026-12-13T23:00:00Z"), calendar: tokyo))
        #expect(!isActive(office, utc("2026-12-13T23:00:00Z")))
    }

    @Test func theFooterNamesTheFirstHoldAndCountsTheRest() {
        let rules = KeepAwakeRules(isManualOn: true, isAppsOn: true, apps: [exporter], isScheduleOn: true)
        let all = holds(rules, running: [exporter], at: date(14, 9))
        #expect(all == [.app(name: "Video Exporter"), .schedule(to: TimeOfDay(hour: 18)), .manual])
        #expect(KeepAwakeText.footer(all) == "awake: Video Exporter +2")
        #expect(KeepAwakeText.footer(holds(rules, at: date(14, 9))) == "awake: schedule to 18:00 +1")
        #expect(KeepAwakeText.footer([.app(name: "Video Exporter")]) == "awake: Video Exporter")
        #expect(KeepAwakeText.footer([.manual]) == "awake: until turned off")
        #expect(KeepAwakeText.footer([]) == nil)
        let end = [KeepAwakeHold.schedule(to: TimeOfDay(hour: 18))]
        #expect(KeepAwakeText.footer(end) == "awake: schedule to 18:00")
        #expect(KeepAwakeText.footer(end, style: .twelveHour) == "awake: schedule to 6:00PM")
    }

    @Test func turnOffSwitchesOffOnlyWhatIsHolding() {
        var rules = KeepAwakeRules(isManualOn: true, isAppsOn: true, apps: [exporter], isScheduleOn: true)
        let kept = rules
        rules.turnOffActive(runningBundleIDs: [], now: date(14, 9), calendar: toronto)
        #expect(!rules.isManualOn && !rules.isScheduleOn && rules.isAppsOn)
        #expect(rules.apps == kept.apps && rules.schedule == kept.schedule)

        rules = kept
        rules.turnOffActive(runningBundleIDs: [exporter.bundleIdentifier], now: date(19, 9), calendar: toronto)
        #expect(!rules.isManualOn && !rules.isAppsOn && rules.isScheduleOn)
    }

    @Test func rulesSurviveARoundTripAndUnreadableOnesAreOff() throws {
        let name = "com.example.keep-awake-tests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(KeepAwakeRules(defaults: defaults) == KeepAwakeRules())
        let rules = KeepAwakeRules(
            isManualOn: true, isAppsOn: true, apps: [exporter, backup], isScheduleOn: true,
            schedule: schedule([.saturday, .sunday], (22, 30), (6, 15)))
        rules.save(to: defaults)
        #expect(KeepAwakeRules(defaults: defaults) == rules)
        defaults.set(Data("{".utf8), forKey: "keepAwake")
        #expect(KeepAwakeRules(defaults: defaults) == KeepAwakeRules())
    }

    @Test(arguments: [("hour", 24), ("hour", -1), ("minute", 60), ("minute", -1), ("hour", Int.max)])
    func savedTimesOutOfRangeReadAsNoRules(key: String, value: Int) throws {
        let name = "com.example.keep-awake-range-tests.\(key).\(value)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let data = try JSONEncoder().encode(KeepAwakeRules(isManualOn: true, isScheduleOn: true))
        var saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var schedule = try #require(saved["schedule"] as? [String: Any])
        var from = try #require(schedule["from"] as? [String: Any])
        from[key] = value
        schedule["from"] = from
        saved["schedule"] = schedule
        defaults.set(try JSONSerialization.data(withJSONObject: saved), forKey: "keepAwake")

        #expect(KeepAwakeRules(defaults: defaults) == KeepAwakeRules())
    }

    /// As 1.5.0 saved them.
    @Test func rulesSavedWithoutADisplayChoiceLetItSleep() throws {
        var saved = try #require(
            JSONSerialization.jsonObject(
                with: JSONEncoder().encode(KeepAwakeRules(isManualOn: true, letsDisplaySleep: false)))
                as? [String: Any])
        saved["letsDisplaySleep"] = nil
        let rules = try JSONDecoder().decode(
            KeepAwakeRules.self, from: JSONSerialization.data(withJSONObject: saved))
        #expect(rules == KeepAwakeRules(isManualOn: true))
    }
}
