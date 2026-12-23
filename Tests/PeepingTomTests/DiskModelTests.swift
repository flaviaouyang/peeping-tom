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

private struct NoCauses: DiskCauseFinding {
    func cause(of program: String, since: Date) throws -> DiskCause? { nil }
}

@MainActor
@Suite struct DiskModelTests {
    private let defaults = UserDefaults(suiteName: "com.example.disk-model.\(UUID())")!
    private let folder = FileManager.default.temporaryDirectory.appending(path: "disk-model-\(UUID())")

    private func monitor(_ disk: FakeDisk, interval: Duration = .seconds(3_600)) -> DiskMonitor {
        DiskMonitor(defaults: defaults, makeRecorder: recorder(disk), interval: interval)
    }

    private func recorder(_ disk: FakeDisk) -> @Sendable () -> DiskRecorder {
        let store = DiskHistoryStore(directory: folder)
        return { DiskRecorder(reader: disk, store: store, causes: NoCauses()) }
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

    @Test func jobsIsAlwaysPlainAndUsageIsOff() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        #expect(model.tone(of: .jobs) == .plain)
        #expect(model.tone(of: .disk) == .none)
        #expect(model.tone(of: .usage) == .none)
    }
}
