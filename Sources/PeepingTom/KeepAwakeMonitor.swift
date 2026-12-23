import Foundation
import Observation
import PeepingTomCore

/// What Keep awake hears from macOS; tests stand in for the system's.
@MainActor
protocol SystemEvents: AnyObject {
    /// The open apps that have a bundle identifier.
    var runningApps: [KeepAwakeApp] { get }

    /// Starts reporting apps launching and quitting, the Mac waking, and changes of the clock or time zone.
    ///
    /// - Parameter onChange: Called after each.
    func start(onChange: @escaping @MainActor () -> Void)

    /// Stops reporting.
    func stop()
}

/// The Keep awake part: what the user chose, why the Mac is awake now, and the power assertion that keeps it so.
@MainActor
@Observable
final class KeepAwakeMonitor {
    /// What the user asked to stay awake for; saved and applied as soon as it changes.
    var rules: KeepAwakeRules {
        didSet {
            guard rules != oldValue else { return }
            rules.save(to: defaults)
            update()
        }
    }
    /// The open apps, as last reported.
    private(set) var runningApps: [KeepAwakeApp] = []
    /// Every reason to stay awake now, the one to name first.
    private(set) var holds: [KeepAwakeHold] = []
    /// Set when macOS refused the assertion, so nothing claims the Mac is being kept awake.
    private(set) var isRefused = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let assertion: (any PowerAssertion)?
    @ObservationIgnored private let displayAssertion: (any PowerAssertion)?
    @ObservationIgnored private let events: (any SystemEvents)?
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    /// Waits for the schedule's next change.
    @ObservationIgnored private var wakeup: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false

    /// Creates the monitor. Nothing is held or observed until ``start()``.
    ///
    /// - Parameters:
    ///   - defaults: Where the rules are saved.
    ///   - assertion: Keeps the Mac awake; nil never does, for snapshots and tests.
    ///   - displayAssertion: Keeps the display on as well, when the rules don't let it sleep; nil never does.
    ///   - events: Reports the open apps and clock changes; nil reports none.
    ///   - calendar: Supplies the time zone for the schedule.
    ///   - now: The current moment.
    ///   - sleep: Waits for a length of time.
    init(
        defaults: UserDefaults, assertion: (any PowerAssertion)? = nil,
        displayAssertion: (any PowerAssertion)? = nil, events: (any SystemEvents)? = nil, calendar: Calendar,
        now: @escaping () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.defaults = defaults
        self.assertion = assertion
        self.displayAssertion = displayAssertion
        self.events = events
        self.calendar = calendar
        self.now = now
        self.sleep = sleep
        rules = KeepAwakeRules(defaults: defaults)
    }

    deinit { wakeup?.cancel() }

    /// The bundle identifiers of the open apps.
    var runningBundleIdentifiers: Set<String> { Set(runningApps.map(\.bundleIdentifier)) }

    /// Whether there is a reason to stay awake that macOS hasn't refused.
    var isAwake: Bool { !holds.isEmpty && !isRefused }

    /// Why the Mac is awake, for the footer.
    ///
    /// - Parameter clock: How times read.
    /// - Returns: The reason, or nil when the Mac may sleep.
    func footerReason(clock: ClockStyle) -> String? {
        isAwake ? KeepAwakeText.footer(holds, style: clock) : nil
    }

    /// Starts observing and applies the rules. Call it at launch.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        events?.start { [weak self] in self?.update() }
        update()
    }

    /// Stops observing and lets the Mac sleep; the rules stay saved.
    func stop() {
        isStarted = false
        events?.stop()
        wakeup?.cancel()
        wakeup = nil
        assertion?.release()
        displayAssertion?.release()
    }

    /// Switches off the ways that are holding the Mac awake now.
    func turnOffActive() {
        rules.turnOffActive(runningBundleIDs: runningBundleIdentifiers, now: now(), calendar: calendar)
    }

    /// Reads the open apps and the moment again, then holds or releases the assertions to match.
    private func update() {
        let apps = events?.runningApps ?? []
        if apps != runningApps { runningApps = apps }
        // One moment for both the holds and the next change, so none can fall between them.
        let moment = now()
        let current = rules.holds(runningBundleIDs: runningBundleIdentifiers, now: moment, calendar: calendar)
        if current != holds { holds = current }
        guard isStarted else { return }
        var isRefused = false
        if let reason = KeepAwakeText.footer(current) {
            isRefused = assertion?.hold(reason: "Peeping Tom \(reason)") == false
            if rules.letsDisplaySleep {
                displayAssertion?.release()
            } else {
                displayAssertion?.hold(reason: "Peeping Tom \(reason)")
            }
        } else {
            assertion?.release()
            displayAssertion?.release()
        }
        if isRefused != self.isRefused { self.isRefused = isRefused }
        scheduleWakeup(after: moment)
    }

    /// Waits for the schedule's first change after `moment`, replacing any earlier wait. One that has already
    /// passed is waited for no time at all, so it applies on the next turn.
    private func scheduleWakeup(after moment: Date) {
        wakeup?.cancel()
        wakeup = nil
        guard rules.isScheduleOn, let next = rules.schedule.nextTransition(after: moment, calendar: calendar) else {
            return
        }
        let delay = Duration.seconds(max(0, next.timeIntervalSince(now())))
        let sleep = sleep
        wakeup = Task { [weak self] in
            guard (try? await sleep(delay)) != nil, !Task.isCancelled else { return }
            self?.update()
        }
    }
}
