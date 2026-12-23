import AppKit
import Foundation
import PeepingTomCore
import Synchronization
import Testing

@testable import PeepingTom

/// A vendor's tool that answers at once, or holds its answer until the test lets it go, and counts the checks.
private final class FakeReader: UsageReader {
    private struct State {
        var count = 0
        var ranOnMain = false
        var cancelled = 0
        var isHeld = false
        var result = UsageState.ready
        var used = 10.0
        var resetsAt = Date() + 86_400
    }

    private let vendor: UsageVendor
    private let state = Mutex(State())

    init(_ vendor: UsageVendor) { self.vendor = vendor }

    var count: Int { state.withLock { $0.count } }
    var cancelled: Int { state.withLock { $0.cancelled } }
    var ranOnMain: Bool { state.withLock { $0.ranOnMain } }

    func answer(_ result: UsageState, used: Double = 10) {
        state.withLock { ($0.result, $0.used) = (result, used) }
    }
    func move(by seconds: TimeInterval) { state.withLock { $0.resetsAt += seconds } }
    func hold(_ isHeld: Bool) { state.withLock { $0.isHeld = isHeld } }

    func read() async throws -> UsageReading {
        let isMain = pthread_main_np() != 0
        state.withLock {
            $0.count += 1
            $0.ranOnMain = $0.ranOnMain || isMain
        }
        do {
            while state.withLock({ $0.isHeld }) { try await Task.sleep(for: .milliseconds(2)) }
        } catch {
            state.withLock { $0.cancelled += 1 }
            throw error
        }
        let (result, used, resetsAt) = state.withLock { ($0.result, $0.used, $0.resetsAt) }
        return UsageReading(
            vendor: vendor, state: result, readAt: Date(),
            limits: result == .ready
                ? [
                    UsageLimit(
                        window: .weekly, usedPercent: used, windowDuration: 604_800, resetsAt: resetsAt)
                ] : [])
    }
}

@MainActor
@Suite struct UsageModelTests {
    private let defaults = UserDefaults(suiteName: "com.example.usage-model.\(UUID())")!
    private let fakes = Dictionary(uniqueKeysWithValues: UsageVendor.allCases.map { ($0, FakeReader($0)) })
    private var counts: [Int] { UsageVendor.allCases.map { fakes[$0]!.count } }

    private func monitor(interval: Duration = .seconds(3_600)) -> UsageMonitor {
        UsageMonitor(defaults: defaults, readers: fakes, interval: interval)
    }

    /// Waits for something a check does, for at most ten seconds.
    private func wait(until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isDone(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isDone())
    }

    /// Turns Usage on and waits for the first check of every vendor.
    private func turnOn(_ monitor: UsageMonitor) async throws {
        monitor.setOn(true)
        try await wait { monitor.usage.count == monitor.vendors.count }
    }

    @Test func usageIsOffAtFirstWithEveryVendorChosen() async throws {
        let monitor = monitor(interval: .milliseconds(1))
        #expect(!monitor.isOn && !monitor.showsNumbers)
        #expect(monitor.vendors == Set(UsageVendor.allCases))
        monitor.startIfNeeded()
        monitor.refresh()
        monitor.refreshIfOld()
        monitor.set(.claude, isOn: false)
        monitor.set(.claude, isOn: true)
        #expect(!monitor.isScheduled && !monitor.isRefreshing)
        try await Task.sleep(for: .milliseconds(30))
        #expect(counts == [0, 0, 0])
        #expect(monitor.tone(at: Date()) == .none)
    }

    @Test func theAppChecksEveryFiveMinutes() {
        #expect(UsageMonitor.interval == .seconds(300))
    }

    @Test func turningOnChecksEveryVendorOffTheMainThread() async throws {
        let monitor = monitor()
        try await turnOn(monitor)
        #expect(counts == [1, 1, 1])
        #expect(!fakes.values.contains { $0.ranOnMain })
        #expect(monitor.checkedAt != nil)
        #expect(monitor.tone(at: Date()) == .well)
        #expect(!monitor.justRefreshed)
        monitor.setOn(false)
        #expect(monitor.usage.isEmpty && monitor.checkedAt == nil && !monitor.isScheduled)
        #expect(monitor.tone(at: Date()) == .none)
    }

    @Test func theSwitchesAreRemembered() {
        let first = UsageMonitor(defaults: defaults, readers: [:])
        first.setOn(true)
        first.set(.antigravity, isOn: false)
        first.showsNumbers = true
        let second = UsageMonitor(defaults: defaults, readers: [:])
        #expect(second.isOn && second.showsNumbers)
        #expect(second.vendors == [.claude, .chatGPT])
        second.set(.antigravity, isOn: true)
        second.showsNumbers = false
        second.setOn(false)
        let third = UsageMonitor(defaults: defaults, readers: [:])
        #expect(!third.isOn && !third.showsNumbers)
        #expect(third.vendors.count == 3)
    }

    @Test func aVendorIsCheckedOnlyWhileItIsOn() async throws {
        let monitor = monitor()
        monitor.set(.claude, isOn: false)
        try await turnOn(monitor)
        #expect(counts == [0, 1, 1])
        monitor.set(.claude, isOn: true)
        try await wait { monitor.usage[.claude] != nil }
        #expect(counts == [1, 1, 1])
        monitor.set(.claude, isOn: false)
        #expect(monitor.usage[.claude] == nil)
        monitor.setOn(false)
    }

    @Test func withEveryVendorOffNothingRuns() async throws {
        let monitor = monitor()
        try await turnOn(monitor)
        for vendor in UsageVendor.allCases { monitor.set(vendor, isOn: false) }
        #expect(monitor.isOn && !monitor.isScheduled)
        #expect(monitor.checkedAt == nil)
        #expect(monitor.tone(at: Date()) == .none)
        monitor.refresh()
        #expect(!monitor.isRefreshing)
        monitor.set(.chatGPT, isOn: true)
        #expect(monitor.isScheduled)
        try await wait { monitor.usage[.chatGPT] != nil }
        #expect(counts == [1, 1, 2])
        monitor.setOn(false)
    }

    @Test func checksRepeatUntilTurnedOff() async throws {
        let monitor = monitor(interval: .milliseconds(5))
        monitor.setOn(true)
        try await wait { counts.allSatisfy { $0 >= 3 } }
        monitor.setOn(false)
        try await Task.sleep(for: .milliseconds(50))
        let ended = counts
        try await Task.sleep(for: .milliseconds(50))
        #expect(counts == ended)
        #expect(monitor.usage.isEmpty)
    }

    @Test func turningOffAsAnIntervalEndsStartsNoCheck() async throws {
        let monitor = monitor(interval: .milliseconds(20))
        try await turnOn(monitor)
        // Holds the main actor past the interval, so the schedule's wait is over but it has not resumed yet. A check
        // that began before the hold is counted during it.
        usleep(60_000)
        let before = counts
        monitor.setOn(false)
        try await Task.sleep(for: .milliseconds(50))
        #expect(counts == before)
        #expect(monitor.usage.isEmpty)
    }

    @Test func turningOffEndsTheToolsAndShowsNothing() async throws {
        for fake in fakes.values { fake.hold(true) }
        let monitor = monitor()
        monitor.setOn(true)
        try await wait { counts == [1, 1, 1] }
        // One vendor at a time, then all of Usage.
        monitor.refresh()
        monitor.set(.claude, isOn: false)
        try await wait { fakes[.claude]!.cancelled == 1 }
        #expect(monitor.isRefreshing)
        monitor.setOn(false)
        try await wait { fakes.values.allSatisfy { $0.cancelled == 1 } }
        #expect(monitor.usage.isEmpty && !monitor.isRefreshing && !monitor.justRefreshed)
    }

    @Test func turningOffTheLastVendorAwaitedEndsTheRefresh() async throws {
        let monitor = monitor()
        try await turnOn(monitor)
        fakes[.claude]!.hold(true)
        monitor.refresh()
        try await wait { counts == [2, 2, 2] }
        try await Task.sleep(for: .milliseconds(30))
        #expect(monitor.isRefreshing)
        monitor.set(.claude, isOn: false)
        #expect(!monitor.isRefreshing)
        monitor.setOn(false)
    }

    @Test func openingThePopoverChecksGently() async throws {
        let monitor = monitor()
        for fake in fakes.values { fake.hold(true) }
        monitor.setOn(true)
        try await wait { counts == [1, 1, 1] }
        // Under way.
        monitor.refreshIfOld()
        for fake in fakes.values { fake.hold(false) }
        try await wait { monitor.usage.count == 3 }
        let checkedAt = try #require(monitor.checkedAt)
        monitor.refreshIfOld(at: checkedAt + 59)
        try await Task.sleep(for: .milliseconds(30))
        #expect(counts == [1, 1, 1])
        monitor.refreshIfOld(at: checkedAt + 60)
        try await wait { counts == [2, 2, 2] }
        #expect(!monitor.isRefreshing)
        monitor.setOn(false)
    }

    @Test func theRefreshKeyChecksOnlyOnTheUsagePageAndIsAcknowledged() async throws {
        let model = AppModel(loader: { [] }, defaults: defaults, usageReaders: fakes)
        try await turnOn(model.usage)
        model.perform(.refresh)
        #expect(!model.usage.isRefreshing)
        model.screen = .usage
        model.perform(.refresh)
        #expect(model.usage.isRefreshing)
        try await wait { model.usage.justRefreshed }
        #expect(counts == [2, 2, 2])
        #expect(!model.usage.isRefreshing)
        model.usage.setOn(false)
        #expect(!model.usage.justRefreshed)
    }

    @Test func usageLeftOnChecksAtLaunchOnce() async throws {
        defaults.set(true, forKey: "showsUsage")
        let model = AppModel(loader: { [] }, defaults: defaults, usageReaders: fakes)
        model.usage.startIfNeeded()
        model.usage.startIfNeeded()
        try await wait { model.usage.usage.count == 3 }
        #expect(counts == [1, 1, 1])
        model.usage.setOn(false)
    }

    @Test func theTabFollowsTheReadings() async throws {
        let model = AppModel(loader: { [] }, defaults: defaults, usageReaders: fakes)
        #expect(model.tone(of: .usage) == .none)
        fakes[.chatGPT]!.answer(.ready, used: 94)
        fakes[.antigravity]!.answer(.notInstalled)
        try await turnOn(model.usage)
        #expect(model.tone(of: .usage) == .attention)
        model.usage.set(.chatGPT, isOn: false)
        #expect(model.tone(of: .usage) == .well)
        model.usage.set(.claude, isOn: false)
        #expect(model.tone(of: .usage) == .none)
        #expect(!model.usage.hasReading)
        model.usage.setOn(false)
    }

    @Test func aFailedCheckKeepsTheLastReading() async throws {
        let monitor = monitor()
        try await turnOn(monitor)
        fakes[.claude]!.answer(.notAnswering)
        monitor.refresh()
        try await wait { !monitor.isRefreshing }
        #expect(monitor.usage[.claude]?.latest.state == .notAnswering)
        #expect(monitor.usage[.claude]?.shown?.limits.count == 1)
        monitor.setOn(false)
    }

    /// Refreshes and waits for every vendor's answer.
    private func checkAgain(_ monitor: UsageMonitor) async throws {
        monitor.refresh()
        try await wait { !monitor.isRefreshing }
    }

    @Test func onlyTurningUsageOnAsksForPermission() {
        let notifier = FakeNotifier()
        defaults.set(true, forKey: "showsUsage")
        let monitor = UsageMonitor(defaults: defaults, readers: [:])
        monitor.notifier = notifier
        monitor.startIfNeeded()
        monitor.setOn(true)
        monitor.setOn(false)
        #expect(notifier.requests == 0)
        monitor.setOn(true)
        #expect(notifier.requests == 1)
        monitor.setOn(false)
        #expect(notifier.requests == 1)
    }

    @Test func aNearlyUsedLimitIsPostedOncePerWindow() async throws {
        let notifier = FakeNotifier()
        let monitor = monitor()
        monitor.notifier = notifier
        fakes[.chatGPT]!.answer(.ready, used: 94)
        try await turnOn(monitor)
        #expect(notifier.posted.map(\.text.title) == ["ChatGPT weekly: 94% used"])
        #expect(notifier.posted.map(\.part) == [.usage])
        fakes[.chatGPT]!.move(by: 60)
        try await checkAgain(monitor)
        #expect(notifier.posted.count == 1)
        monitor.setOn(false)

        // A relaunch remembers it, and still posts the next window.
        let relaunched = self.monitor()
        relaunched.notifier = notifier
        try await turnOn(relaunched)
        #expect(notifier.posted.count == 1)
        fakes[.chatGPT]!.move(by: 604_800)
        try await checkAgain(relaunched)
        #expect(notifier.posted.count == 2)
        relaunched.setOn(false)
    }

    @Test func anAlertWaitsForThePermissionAndIsThenGivenOnce() async throws {
        let notifier = FakeNotifier()
        notifier.isUndecided = true
        let monitor = monitor()
        monitor.notifier = notifier
        fakes[.chatGPT]!.answer(.ready, used: 95)
        try await turnOn(monitor)
        try await checkAgain(monitor)
        #expect(notifier.posted.isEmpty && notifier.refused == 0)
        notifier.answer(true)
        #expect(notifier.posted.map(\.text.title) == ["ChatGPT weekly: 95% used"])
        try await checkAgain(monitor)
        #expect(notifier.posted.count == 1)
        monitor.setOn(false)

        let relaunched = self.monitor()
        relaunched.notifier = notifier
        relaunched.startIfNeeded()
        try await turnOn(relaunched)
        #expect(notifier.posted.count == 1)
        relaunched.setOn(false)
    }

    @Test func aRefusedNotificationIsTriedAgain() async throws {
        let notifier = FakeNotifier()
        notifier.isAllowed = false
        let monitor = monitor()
        monitor.notifier = notifier
        fakes[.chatGPT]!.answer(.ready, used: 95)
        try await turnOn(monitor)
        #expect(notifier.posted.isEmpty && notifier.refused == 1)
        notifier.isAllowed = true
        for _ in 1...2 { try await checkAgain(monitor) }
        #expect(notifier.posted.count == 1 && notifier.refused == 1)
        monitor.setOn(false)
    }

    @Test func anAlertBeingSentIsNotSentAgain() async throws {
        let notifier = FakeNotifier()
        notifier.isSlow = true
        let monitor = monitor()
        monitor.notifier = notifier
        fakes[.chatGPT]!.answer(.ready, used: 95)
        try await turnOn(monitor)
        try await checkAgain(monitor)
        #expect(notifier.posted.count == 1)
        #expect(defaults.data(forKey: "usageAlerts") == nil)
        notifier.settle()
        #expect(defaults.data(forKey: "usageAlerts") != nil)
        try await checkAgain(monitor)
        #expect(notifier.posted.count == 1)
        monitor.setOn(false)
    }

    @Test func aVendorTurnedOffPostsNothing() async throws {
        let notifier = FakeNotifier()
        let monitor = monitor()
        monitor.notifier = notifier
        fakes[.claude]!.answer(.ready, used: 95)
        monitor.set(.claude, isOn: false)
        try await turnOn(monitor)
        #expect(notifier.posted.isEmpty)
        monitor.setOn(false)
    }

    @Test func checkingEndsWithItsMonitor() async throws {
        weak var gone: UsageMonitor?
        do {
            let monitor = monitor()
            gone = monitor
            try await turnOn(monitor)
        }
        try await wait { gone == nil }
    }

    @Test func aModelWithoutReadersAsksNoTool() {
        let model = AppModel(loader: { [] }, defaults: defaults)
        model.usage.setOn(true)
        model.usage.refresh()
        #expect(!model.usage.isScheduled && !model.usage.isRefreshing)
    }
}

@MainActor
@Suite struct MenuBarUsageTests {
    @Test func drawsAWiderImageThatKeepsItsColoursForEveryVendorAdded() throws {
        func image(_ vendors: Set<UsageVendor>) throws -> NSImage {
            let numbers = UsageMenuBar(isOn: true, showsNumbers: true, vendors: vendors, usage: [:], now: Date())
            return MenuBarUsage.image(try #require(numbers))
        }
        let one = try image([.claude])
        let all = try image(Set(UsageVendor.allCases))
        #expect(one.size.height == 22)
        #expect(all.size.width > one.size.width)
        #expect(!all.isTemplate)
    }

    /// The width of the image for Claude with two shares used, or nil for unknown ones.
    private func width(_ session: Double?, _ weekly: Double?) throws -> CGFloat {
        let limits = [(UsageLimit.Window.session, session), (.weekly, weekly)].map {
            UsageLimit(window: $0, usedPercent: $1, windowDuration: nil, resetsAt: nil)
        }
        let usage = VendorUsage(UsageReading(vendor: .claude, state: .ready, readAt: Date(), limits: limits))
        let numbers = UsageMenuBar(
            isOn: true, showsNumbers: true, vendors: [.claude], usage: [.claude: usage], now: Date())
        return MenuBarUsage.image(try #require(numbers)).size.width
    }

    @Test func theWidthStaysUntilANumberNeedsItsPill() throws {
        let usual = try width(27, 56)
        #expect(try width(nil, nil) == usual)
        #expect(try width(0, nil) == usual)
        // The pill's room on both sides comes on top, so it takes none of the gaps.
        #expect(try width(27, 92) == usual + 2 * MenuBarUsage.pillPadding)
        #expect(try width(95, 92) == usual + 2 * MenuBarUsage.pillPadding)
    }

    @Test func twoPillsStayApart() {
        let pills = [-1, 1].map { MenuBarUsage.pill(right: 40, line: $0, width: 20) }
        #expect(pills[1].minY - pills[0].maxY >= 1)
        #expect(pills[0].minY >= 1 && pills[1].maxY <= 21)
    }
}
