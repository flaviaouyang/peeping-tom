import Foundation
import PeepingTomCore
import Synchronization
import Testing

@testable import PeepingTom

/// A disk that takes a set amount before each reading, and counts the readings.
private final class FakeDisk: DiskReader {
    private let state = Mutex((count: 0, fails: false))
    private let step: UInt64

    init(step: UInt64 = 1_000_000_000) { self.step = step }

    var count: Int { state.withLock { $0.count } }

    func fail(_ fails: Bool) { state.withLock { $0.fails = fails } }

    func read() throws -> DiskReading {
        try state.withLock { state in
            state.count += 1
            if state.fails { throw DiskReadError.noCounter }
            let bytes = UInt64(state.count) * step
            return DiskReading(
                bootSession: "boot", counter: DiskCounter(source: .smart, bytes: bytes),
                processes: [ProcessWrites(key: "7:1", name: "com.example.indexer", bytes: bytes)])
        }
    }
}

/// Keeps what would have been asked of macOS.
final class FakeNotifier: Notifier {
    private(set) var requests = 0
    /// What macOS took.
    private(set) var posted: [(text: any NotificationText, part: PartTab)] = []
    /// How many it refused.
    private(set) var refused = 0
    /// Whether macOS takes notifications.
    var isAllowed = true
    /// Whether the user leaves the question open, until `answer`.
    var isUndecided = false
    /// Whether macOS takes its time to say what became of a notification, until `settle`.
    var isSlow = false
    private var questions: [@MainActor (Bool) -> Void] = []
    private var unsettled: [@MainActor () -> Void] = []

    func requestPermission(then completion: @escaping @MainActor (Bool) -> Void) {
        requests += 1
        if isUndecided { questions.append(completion) } else { completion(isAllowed) }
    }

    func post(
        _ text: any NotificationText, opening part: PartTab, then completion: @escaping @MainActor (Bool) -> Void
    ) {
        let isTaken = isAllowed && !isUndecided
        if isTaken { posted.append((text, part)) } else { refused += 1 }
        if isSlow { unsettled.append { completion(isTaken) } } else { completion(isTaken) }
    }

    /// Answers the open questions.
    func answer(_ isAllowed: Bool) {
        (self.isAllowed, isUndecided) = (isAllowed, false)
        for question in questions { question(isAllowed) }
        questions = []
    }

    /// Says what became of the notifications.
    func settle() {
        for report in unsettled { report() }
        unsettled = []
    }
}

private struct NoCauses: DiskCauseFinding {
    func cause(of program: String, since: Date) throws -> DiskCause? { nil }
}

/// Holds a judgement until the test lets it go.
private final class HeldCauses: DiskCauseFinding {
    private let asked = Mutex(false)
    private let held = DispatchSemaphore(value: 0)

    var isAsked: Bool { asked.withLock { $0 } }

    func release() { held.signal() }

    func cause(of program: String, since: Date) throws -> DiskCause? {
        asked.withLock { $0 = true }
        _ = held.wait(timeout: .now() + 10)
        return nil
    }
}

@MainActor
@Suite struct DiskModelTests {
    private let defaults = UserDefaults(suiteName: "com.example.disk-model.\(UUID())")!
    private let folder = FileManager.default.temporaryDirectory.appending(path: "disk-model-\(UUID())")

    private func monitor(_ disk: FakeDisk, interval: Duration = .seconds(3_600)) -> DiskMonitor {
        DiskMonitor(defaults: defaults, makeRecorder: recorder(disk), interval: interval)
    }

    private func recorder(
        _ disk: FakeDisk, causes: any DiskCauseFinding = NoCauses()
    ) -> @Sendable () -> DiskRecorder {
        let store = DiskHistoryStore(directory: folder)
        return { DiskRecorder(reader: disk, store: store, causes: causes) }
    }

    /// Waits for something the sampling task does, for at most ten seconds.
    private func wait(until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isDone(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isDone())
    }

    private func removeFolder() { try? FileManager.default.removeItem(at: folder) }

    @Test func diskIsOffAtFirstAndReadsNothing() async throws {
        let disk = FakeDisk()
        let monitor = monitor(disk, interval: .milliseconds(1))
        #expect(!monitor.isOn)
        #expect(!monitor.isSampling)
        #expect(monitor.tone == .none)
        monitor.refresh()
        #expect(!monitor.isSampling)
        try await Task.sleep(for: .milliseconds(30))
        #expect(disk.count == 0)
    }

    @Test func theAppSamplesEveryFiveMinutes() {
        #expect(DiskMonitor.interval == .seconds(300))
    }

    @Test func aChangedLimitIsSavedAndAppliedAtOnce() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        let monitor = monitor(disk)
        monitor.limits[.diskHour] = 60
        #expect(!monitor.isSampling)

        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        monitor.refresh()
        try await wait { if case .ready = monitor.state { true } else { false } }
        monitor.limits[.diskHour] = 1

        try await wait {
            if case .ready(let summary) = monitor.state { summary.exceeded.contains(.diskHour) } else { false }
        }
        #expect(monitor.tone == .attention)
        #expect(DiskMonitor(defaults: defaults, makeRecorder: nil).limits[.diskHour] == 1)
        monitor.setOn(false)
    }

    @Test func turningOnSamplesAtOnceAndIsRemembered() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        let monitor = monitor(disk)
        monitor.setOn(true)
        #expect(monitor.state == .collecting)
        try await wait { monitor.checkedAt != nil }
        // One reading has nothing to compare with.
        #expect(monitor.state == .collecting)
        #expect(monitor.tone == .none)
        #expect(disk.count == 1)
        #expect(DiskMonitor(defaults: defaults, makeRecorder: nil).isOn)
        monitor.setOn(false)
        #expect(!DiskMonitor(defaults: defaults, makeRecorder: nil).isOn)
    }

    @Test func aRefreshSamplesNowAndShowsTheAmounts() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        let monitor = monitor(disk)
        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        monitor.refresh()
        #expect(monitor.isRefreshing)
        try await wait { !monitor.isRefreshing }
        #expect(disk.count == 2)
        guard case .ready(let summary) = monitor.state else {
            Issue.record("No amounts after two readings")
            return
        }
        #expect(summary.hourBytes == 1_000_000_000)
        #expect(monitor.tone == .well)
        monitor.setOn(false)
        #expect(monitor.tone == .none)
    }

    @Test func onlyARefreshOfTheDiskIsAcknowledgedAndNotForLong() async throws {
        defer { removeFolder() }
        let model = AppModel(loader: { [] }, defaults: defaults, diskRecorder: recorder(FakeDisk()))
        model.disk.setOn(true)
        try await wait { model.disk.checkedAt != nil }
        #expect(!model.disk.justRefreshed)
        model.perform(.refresh)
        try await wait { model.justRefreshed }
        #expect(!model.disk.justRefreshed)
        model.disk.refresh()
        try await wait { model.disk.justRefreshed }
        #expect(!model.disk.isRefreshing)
        try await wait { !model.disk.justRefreshed }
        model.disk.refresh()
        try await wait { model.disk.justRefreshed }
        model.disk.setOn(false)
        #expect(!model.disk.justRefreshed)
    }

    @Test func aProgramOverItsLimitTurnsTheTabRed() async throws {
        defer { removeFolder() }
        let monitor = monitor(FakeDisk(step: 6_000_000_000))
        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        monitor.refresh()
        try await wait { !monitor.isRefreshing }
        #expect(monitor.tone == .attention)
        monitor.setOn(false)
    }

    @Test func samplingRepeatsUntilTurnedOff() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        let monitor = monitor(disk, interval: .milliseconds(5))
        monitor.setOn(true)
        try await wait { disk.count >= 3 }
        monitor.setOn(false)
        #expect(!monitor.isSampling)
        // A reading already under way may still end; none starts after it.
        try await Task.sleep(for: .milliseconds(100))
        let count = disk.count
        try await Task.sleep(for: .milliseconds(100))
        #expect(disk.count == count)
        #expect(monitor.state == .collecting)
        #expect(monitor.checkedAt == nil)
    }

    @Test func samplingEndsWithItsMonitor() async throws {
        defer { removeFolder() }
        weak var disk: FakeDisk?
        weak var gone: DiskMonitor?
        do {
            let reader = FakeDisk()
            let monitor = monitor(reader)
            (disk, gone) = (reader, monitor)
            monitor.setOn(true)
            try await wait { monitor.checkedAt != nil }
        }
        try await wait { gone == nil }
        // The recorder, which holds the reader, is let go long before the next sample would be due.
        try await wait { disk == nil }
    }

    @Test func aFailedReadingIsMutedAndTheNextOneRecovers() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        disk.fail(true)
        let monitor = monitor(disk)
        monitor.setOn(true)
        try await wait { monitor.state == .unreadable }
        #expect(monitor.tone == .none)
        disk.fail(false)
        monitor.refresh()
        try await wait { !monitor.isRefreshing }
        #expect(monitor.state == .collecting)
        monitor.setOn(false)
    }

    @Test func diskLeftOnSamplesAtLaunch() async throws {
        defer { removeFolder() }
        defaults.set(true, forKey: "showsDisk")
        let disk = FakeDisk()
        let model = AppModel(loader: { [] }, defaults: defaults, diskRecorder: recorder(disk))
        model.disk.startIfNeeded()
        model.disk.startIfNeeded()
        try await wait { model.disk.checkedAt != nil }
        #expect(disk.count == 1)
        model.disk.setOn(false)
    }

    @Test func aRefreshReadsTheDiskOnlyOnTheDiskPage() async throws {
        defer { removeFolder() }
        let disk = FakeDisk()
        let model = AppModel(loader: { [] }, defaults: defaults, diskRecorder: recorder(disk))
        model.disk.setOn(true)
        try await wait { model.disk.checkedAt != nil }
        model.perform(.refresh)
        #expect(!model.disk.isRefreshing)
        model.screen = .disk
        model.perform(.refresh)
        #expect(model.disk.isRefreshing)
        try await wait { !model.disk.isRefreshing }
        #expect(disk.count == 2)
        model.disk.setOn(false)
    }

    @Test func permissionIsAskedOnlyWhenTheUserTurnsDiskOn() {
        defer { removeFolder() }
        let notifier = FakeNotifier()
        let monitor = monitor(FakeDisk())
        monitor.notifier = notifier
        monitor.refresh()
        monitor.setOn(false)
        #expect(notifier.requests == 0)
        monitor.setOn(true)
        monitor.setOn(true)
        #expect(notifier.requests == 1)
        monitor.setOn(false)
        #expect(notifier.requests == 1)
    }

    @Test func diskLeftOnAsksForNoPermissionAtLaunch() async throws {
        defer { removeFolder() }
        defaults.set(true, forKey: "showsDisk")
        let notifier = FakeNotifier()
        let monitor = monitor(FakeDisk())
        monitor.notifier = notifier
        monitor.startIfNeeded()
        try await wait { monitor.checkedAt != nil }
        #expect(notifier.requests == 0)
        monitor.setOn(false)
    }

    @Test func theFirstCheckAtLaunchWaitsForTheNotifier() async throws {
        defer { removeFolder() }
        // A reading from just before the launch, so the first check already finds a program over its limit.
        let disk = FakeDisk(step: 6_000_000_000)
        try await recorder(disk)().sample()
        defaults.set(true, forKey: "showsDisk")
        let monitor = monitor(disk)
        try await Task.sleep(for: .milliseconds(50))
        #expect(!monitor.isSampling)
        #expect(disk.count == 1)
        let notifier = FakeNotifier()
        monitor.notifier = notifier
        monitor.startIfNeeded()
        try await wait { monitor.checkedAt != nil }
        #expect(notifier.posted.count == 1)
        monitor.setOn(false)
    }

    @Test func nothingStartsAtLaunchWhileDiskIsOff() {
        let monitor = monitor(FakeDisk())
        monitor.startIfNeeded()
        #expect(!monitor.isSampling)
    }

    @Test func aProgramOverItsLimitIsToldOnce() async throws {
        defer { removeFolder() }
        let notifier = FakeNotifier()
        let monitor = monitor(FakeDisk(step: 6_000_000_000))
        monitor.notifier = notifier
        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        // One reading has nothing to compare with.
        #expect(notifier.posted.isEmpty)
        for _ in 1...2 {
            monitor.refresh()
            try await wait { !monitor.isRefreshing }
        }
        #expect(notifier.posted.map(\.text.title) == ["com.example.indexer is writing a lot"])
        #expect(notifier.posted.map(\.part) == [.disk])
        monitor.setOn(false)
    }

    @Test func turningDiskOffDuringACheckSavesAndSendsNothing() async throws {
        defer { removeFolder() }
        let notifier = FakeNotifier()
        let causes = HeldCauses()
        let monitor = DiskMonitor(
            defaults: defaults, makeRecorder: recorder(FakeDisk(step: 6_000_000_000), causes: causes),
            interval: .seconds(3_600))
        monitor.notifier = notifier
        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        monitor.refresh()
        try await wait { causes.isAsked }
        monitor.setOn(false)
        let store = DiskHistoryStore(directory: folder)
        let saved = store.load()
        causes.release()
        try await Task.sleep(for: .milliseconds(100))
        #expect(notifier.posted.isEmpty)
        #expect(store.load() == saved)
        // The alert nobody saw is given once Disk is on again.
        causes.release()
        monitor.setOn(true)
        try await wait { monitor.checkedAt != nil }
        #expect(notifier.posted.count == 1)
        monitor.setOn(false)
    }

    @Test func aClickedNotificationOpensTheDiskPage() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        var shown = 0
        model.showPopover = { shown += 1 }
        let job = Job(label: "com.example.first", source: .userAgent, triggers: [.atLoad])
        for screen in [AppModel.Screen.schedule, .settings, .appearance, .shortcuts] {
            model.screen = screen
            model.selectedJob = job
            model.recordingAction = .refresh
            model.open(.disk)
            #expect(model.screen == .disk)
            #expect(model.tab == .disk)
            #expect(model.selectedJob == nil)
            #expect(model.recordingAction == nil)
        }
        #expect(shown == 4)
    }

    @Test func aNotificationNamesThePartItOpens() {
        for part in PartTab.allCases { #expect(PartTab(userInfo: part.userInfo) == part) }
        #expect(PartTab(userInfo: [:]) == nil)
        #expect(PartTab(userInfo: ["part": "com.example"]) == nil)
    }

    @Test func onlyAnAppBundleMayUseTheSystemsNotifications() {
        let app = URL(filePath: "/com.example/Example.app")
        #expect(SystemNotifier.isAvailable(bundle: app, identifier: "com.example.app"))
        #expect(!SystemNotifier.isAvailable(bundle: app, identifier: nil))
        #expect(!SystemNotifier.isAvailable(bundle: URL(filePath: "/com.example/debug"), identifier: "com.example.app"))
        #expect(SystemNotifier { _ in } == nil)
    }

    @Test func settingsGoesBackToTheTabItWasOpenedFrom() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        #expect(model.tab == .jobs)
        for tab in PartTab.allCases {
            model.screen = tab.screen
            model.perform(.settings)
            #expect(model.tab == tab)
            model.screen = .appearance
            model.back()
            model.back()
            #expect(model.screen == tab.screen)
        }
    }

    @Test func escapeOnDiskClosesThePopoverWhateverRowIsPicked() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        model.show([Job(label: "com.example.first", source: .userAgent, triggers: [.atLoad])], at: Date())
        var closed = false
        model.closePopover = { closed = true }
        model.perform(.next)
        #expect(model.keyboardRow != nil)
        model.screen = .disk
        model.back()
        #expect(closed)
    }

    @Test func jobsIsAlwaysPlainAndTheOthersStartOff() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        #expect(model.tone(of: .jobs) == .plain)
        #expect(model.tone(of: .disk) == .none)
        #expect(model.tone(of: .usage) == .none)
    }
}
