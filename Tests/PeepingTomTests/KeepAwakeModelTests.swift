import Foundation
import PeepingTomCore
import Testing

@testable import PeepingTom

/// Keeps what would have been asked of macOS.
private final class FakeAssertion: PowerAssertion {
    private(set) var reason: String?
    private(set) var releases = 0
    var isRefused = false
    /// Runs while the assertion is being applied, to let time pass.
    var onHold: () -> Void = {}

    func hold(reason: String) -> Bool {
        onHold()
        if !isRefused { self.reason = reason }
        return !isRefused
    }

    func release() {
        if reason != nil { releases += 1 }
        reason = nil
    }
}

/// Apps opened and closed by the test.
private final class FakeEvents: SystemEvents {
    var runningApps: [KeepAwakeApp] = []
    private var onChange: (@MainActor () -> Void)?

    var isObserving: Bool { onChange != nil }

    func start(onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
    func report() { onChange?() }
}

@MainActor
private final class Clock {
    var now: Date

    init(_ now: Date) { self.now = now }
}

@MainActor
@Suite struct KeepAwakeModelTests {
    private let defaults: UserDefaults
    private let assertion = FakeAssertion()
    private let displayAssertion = FakeAssertion()
    private let events = FakeEvents()
    private let exporter = KeepAwakeApp(bundleIdentifier: "com.example.exporter", name: "Video Exporter")
    private var calendar = Calendar(identifier: .gregorian)
    /// Monday, Jan 5, 2026, 07:00 GMT: an hour before the default schedule.
    private let clock = Clock(Date(timeIntervalSince1970: 1_767_596_400))

    init() {
        let suite = "com.example.keep-awake.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        calendar.timeZone = .gmt
    }

    private func monitor(
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) -> KeepAwakeMonitor {
        KeepAwakeMonitor(
            defaults: defaults, assertion: assertion, displayAssertion: displayAssertion, events: events,
            calendar: calendar, now: { [clock] in clock.now }, sleep: sleep)
    }

    @Test func holdsOnlyBetweenStartAndStop() {
        let monitor = monitor()
        monitor.rules.isManualOn = true
        #expect(assertion.reason == nil)

        monitor.start()
        #expect(assertion.reason == "Peeping Tom awake: until turned off")
        #expect(monitor.isAwake)

        monitor.stop()
        #expect(assertion.reason == nil)
        #expect(assertion.releases == 1)
        #expect(!events.isObserving)

        monitor.rules.isManualOn = false
        monitor.rules.isManualOn = true
        #expect(assertion.reason == nil)
    }

    @Test func rulesAreSavedAndAppliedAtLaunch() {
        monitor().rules.isManualOn = true

        let relaunched = monitor()
        relaunched.start()

        #expect(relaunched.isAwake)
    }

    @Test func followsChosenAppsAndUpdatesTheReason() {
        let monitor = monitor()
        monitor.rules = KeepAwakeRules(isAppsOn: true, apps: [exporter])
        monitor.start()
        #expect(assertion.reason == nil)

        events.runningApps = [exporter]
        events.report()
        #expect(assertion.reason == "Peeping Tom awake: Video Exporter")
        #expect(monitor.runningBundleIdentifiers == ["com.example.exporter"])

        monitor.rules.isManualOn = true
        #expect(assertion.reason == "Peeping Tom awake: Video Exporter +1")
        #expect(monitor.footerReason(clock: .twentyFourHour) == "awake: Video Exporter +1")

        monitor.rules.isManualOn = false
        events.runningApps = []
        events.report()
        #expect(assertion.reason == nil)
        #expect(assertion.releases == 1)
        #expect(monitor.footerReason(clock: .twentyFourHour) == nil)
    }

    @Test func theDisplayStaysOnOnlyWhenAskedAndOnlyWhileAwake() {
        let monitor = monitor()
        monitor.rules.isManualOn = true
        monitor.start()
        #expect(assertion.reason != nil)
        #expect(displayAssertion.reason == nil)

        monitor.rules.letsDisplaySleep = false
        #expect(displayAssertion.reason == "Peeping Tom awake: until turned off")

        monitor.rules.letsDisplaySleep = true
        #expect(displayAssertion.reason == nil)
        #expect(assertion.releases == 0)

        monitor.rules.letsDisplaySleep = false
        monitor.turnOffActive()
        #expect(displayAssertion.reason == nil)
        #expect(!monitor.rules.letsDisplaySleep)

        monitor.rules.isManualOn = true
        monitor.stop()
        #expect(displayAssertion.reason == nil)
    }

    @Test func turningOffSwitchesOffOnlyWhatHolds() {
        let monitor = monitor()
        monitor.rules = KeepAwakeRules(isManualOn: true, isAppsOn: true, apps: [exporter], isScheduleOn: true)
        monitor.start()

        monitor.turnOffActive()

        #expect(!monitor.rules.isManualOn)
        #expect(monitor.rules.isAppsOn)
        #expect(monitor.rules.isScheduleOn)
        #expect(assertion.reason == nil)
    }

    @Test func aRefusedAssertionIsNotReportedAsAwake() {
        assertion.isRefused = true
        let monitor = monitor()
        monitor.rules.isManualOn = true
        monitor.start()

        #expect(!monitor.isAwake)
        #expect(monitor.footerReason(clock: .twentyFourHour) == nil)

        assertion.isRefused = false
        events.report()
        #expect(monitor.isAwake)
    }

    /// Wake, clock and time zone changes all arrive as a report.
    @Test func aReportAfterTheClockMovedAppliesTheSchedule() {
        let monitor = monitor()
        monitor.rules.isScheduleOn = true
        monitor.start()
        #expect(assertion.reason == nil)

        clock.now += 2 * 3600
        events.report()
        #expect(assertion.reason == "Peeping Tom awake: schedule to 18:00")

        clock.now += 10 * 3600
        events.report()
        #expect(assertion.reason == nil)
    }

    @Test(.timeLimit(.minutes(1))) func waitsForEachBoundaryOfTheSchedule() async {
        let (delays, delayed) = AsyncStream.makeStream(of: Duration.self)
        let (wakes, wake) = AsyncStream.makeStream(of: Void.self)
        let monitor = monitor { delay in
            delayed.yield(delay)
            // A cancelled wait ends the iteration with nothing.
            var iterator = wakes.makeAsyncIterator()
            guard await iterator.next() != nil else { throw CancellationError() }
        }
        var asked = delays.makeAsyncIterator()
        monitor.rules.isScheduleOn = true
        monitor.start()
        #expect(await asked.next() == .seconds(3600))

        clock.now += 3600
        wake.yield()

        #expect(await asked.next() == .seconds(10 * 3600))
        #expect(assertion.reason == "Peeping Tom awake: schedule to 18:00")
        monitor.stop()
    }

    /// The schedule ends while the assertion is applied, after the holds were read and before the wait is set.
    @Test(.timeLimit(.minutes(1))) func aBoundaryPassedDuringAnUpdateIsAppliedAtOnce() async {
        let (delays, delayed) = AsyncStream.makeStream(of: Duration.self)
        let monitor = monitor { delay in
            delayed.yield(delay)
            if delay > .zero { try await Task.sleep(for: delay) }
        }
        var asked = delays.makeAsyncIterator()
        clock.now += 11 * 3600 - 1
        assertion.onHold = { [clock] in MainActor.assumeIsolated { clock.now += 2 } }
        monitor.rules.isScheduleOn = true
        monitor.start()
        #expect(assertion.reason == "Peeping Tom awake: schedule to 18:00")

        #expect(await asked.next() == .zero)
        // The next wait, for tomorrow morning, follows the reevaluation.
        #expect(await asked.next() == .seconds(14 * 3600 - 1))
        #expect(assertion.reason == nil)
        monitor.stop()
    }

    @Test func waitsForNothingWithoutASchedule() async {
        let (delays, delayed) = AsyncStream.makeStream(of: Duration.self)
        let monitor = monitor { delay in
            delayed.yield(delay)
            try await Task.sleep(for: delay)
        }
        monitor.rules.isManualOn = true
        monitor.start()
        await Task.yield()
        delayed.finish()

        var asked = delays.makeAsyncIterator()
        #expect(await asked.next() == nil)
        monitor.stop()
    }

    @Test func aModelWithoutTheSystemNeverHolds() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        model.keepAwake.rules.isManualOn = true
        model.keepAwake.start()

        #expect(model.keepAwake.isAwake)
        #expect(assertion.reason == nil)
    }
}
