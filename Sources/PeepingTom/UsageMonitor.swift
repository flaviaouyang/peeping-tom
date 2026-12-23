import Foundation
import Observation
import PeepingTomCore

/// The Usage part: its switches, a check of every vendor that is on every five minutes, and what the checks found.
@MainActor
@Observable
final class UsageMonitor {
    /// Whether Usage is on; saved across launches, and off until the user turns it on.
    private(set) var isOn: Bool
    /// The vendors to ask while Usage is on; saved across launches, and all of them until the user turns one off.
    private(set) var vendors: Set<UsageVendor>
    /// Whether the menu bar should show numbers; saved across launches, and off until the user turns it on.
    var showsNumbers: Bool {
        didSet { defaults.set(showsNumbers, forKey: "showsUsageNumbers") }
    }
    /// What is known of each vendor that is on; a vendor is missing until its first check ends.
    private(set) var usage: [UsageVendor: VendorUsage] = [:]
    /// When the last check ended, or nil before one has.
    private(set) var checkedAt: Date?
    /// Whether a check the user asked for is in progress.
    private(set) var isRefreshing = false
    /// Set for a moment after a check the user asked for, so the footer can say it happened.
    private(set) var justRefreshed = false

    /// The time between two checks.
    static let interval = Duration.seconds(300)
    /// How old the last check must be for opening the popover to start another.
    static let minimumAge: TimeInterval = 60

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let readers: [UsageVendor: any UsageReader]
    @ObservationIgnored private let interval: Duration
    /// Where alerts go; the app delegate sets it in a real app, so tests and snapshots never touch the system's.
    @ObservationIgnored var notifier: (any Notifier)?
    /// The alerts already given; saved across launches.
    @ObservationIgnored private var alerts: UsageAlerts
    /// The alerts handed to the notifier that it hasn't answered for yet.
    @ObservationIgnored private var pending: [UsageAlert] = []
    /// How many questions for permission the user hasn't answered; alerts wait for the answer.
    @ObservationIgnored private var openQuestions = 0
    @ObservationIgnored private var schedule: Task<Void, Never>?
    /// The checks in progress.
    @ObservationIgnored private var checks: [UsageVendor: Task<Void, Never>] = [:]
    /// Clears `justRefreshed`.
    @ObservationIgnored private var acknowledgement: Task<Void, Never>?

    /// Creates the monitor. When Usage was left on, checking waits for `startIfNeeded()`.
    ///
    /// - Parameters:
    ///   - defaults: Where the switches are saved.
    ///   - readers: What asks each vendor's tool; a vendor without one is never asked, for snapshots and tests.
    ///   - interval: The time between two checks.
    init(
        defaults: UserDefaults, readers: [UsageVendor: any UsageReader], interval: Duration = UsageMonitor.interval
    ) {
        self.defaults = defaults
        self.readers = readers
        self.interval = interval
        isOn = defaults.bool(forKey: "showsUsage")
        // The vendors turned off are saved, so one added in a later version starts on, as the others did.
        let off = defaults.stringArray(forKey: "usageVendorsOff") ?? []
        vendors = Set(UsageVendor.allCases.filter { !off.contains($0.rawValue) })
        showsNumbers = defaults.bool(forKey: "showsUsageNumbers")
        let saved = defaults.data(forKey: "usageAlerts")
        alerts = saved.flatMap { try? JSONDecoder().decode(UsageAlerts.self, from: $0) } ?? UsageAlerts()
    }

    deinit {
        schedule?.cancel()
        for check in checks.values { check.cancel() }
    }

    /// Whether checks are scheduled.
    var isScheduled: Bool { schedule != nil }

    /// Whether any vendor that is on answered its last check.
    var hasReading: Bool { usage.values.contains { $0.latest.state == .ready } }

    /// How the Usage tab is coloured.
    ///
    /// - Parameter now: The current time.
    /// - Returns: The tone.
    func tone(at now: Date) -> PartTone {
        guard isOn else { return .none }
        return switch UsageStanding(usage.values, at: now) {
        case .unread: .none
        case .well: .well
        case .attention: .attention
        }
    }

    /// Starts checking when Usage was left on. Call it at launch once `notifier` is set.
    func startIfNeeded() {
        if isOn, !isScheduled { start() }
    }

    /// Turns Usage on, which checks at once and then every interval, or off, which stops at once and forgets what was
    /// found.
    ///
    /// - Parameter isOn: Whether Usage should be on.
    func setOn(_ isOn: Bool) {
        guard isOn != self.isOn else { return }
        self.isOn = isOn
        defaults.set(isOn, forKey: "showsUsage")
        if isOn {
            askPermission()
            start()
        } else {
            stop()
        }
    }

    /// Turns a vendor on, which checks it at once while Usage is on, or off, which stops its check and forgets what
    /// was found.
    ///
    /// - Parameters:
    ///   - vendor: The vendor.
    ///   - isOn: Whether it should be on.
    func set(_ vendor: UsageVendor, isOn: Bool) {
        guard isOn != vendors.contains(vendor) else { return }
        if isOn { vendors.insert(vendor) } else { vendors.remove(vendor) }
        defaults.set(
            UsageVendor.allCases.filter { !vendors.contains($0) }.map(\.rawValue), forKey: "usageVendorsOff")
        guard self.isOn else { return }
        if vendors.isEmpty {
            stop()
        } else if isOn {
            if isScheduled { check(vendor) } else { start() }
        } else {
            checks.removeValue(forKey: vendor)?.cancel()
            usage[vendor] = nil
            endIfDone()
        }
    }

    /// Checks now, for a refresh the user asked for; the next check is an interval later. Does nothing while Usage or
    /// every vendor is off.
    func refresh() {
        guard isOn, vendors.contains(where: { readers[$0] != nil }) else { return }
        isRefreshing = true
        clearAcknowledgement()
        // Checks already under way answer for their vendors.
        start()
    }

    /// Checks when the popover opens, unless a check is under way or ended less than ``minimumAge`` ago.
    ///
    /// - Parameter now: The current time.
    func refreshIfOld(at now: Date = Date()) {
        guard isOn, checks.isEmpty else { return }
        // A clock set back must not hold off the next check.
        if let checkedAt, (0..<Self.minimumAge).contains(now.timeIntervalSince(checkedAt)) { return }
        start()
    }

    /// Shows readings directly; snapshots use it, since they never ask a tool.
    ///
    /// - Parameters:
    ///   - readings: The readings, oldest first; several of one vendor follow each other as its checks would.
    ///   - moment: When the last check ended.
    func show(_ readings: [UsageReading], at moment: Date) {
        usage = [:]
        for reading in readings { take(reading) }
        checkedAt = moment
    }

    private func take(_ reading: UsageReading) {
        if usage[reading.vendor]?.update(with: reading) == nil { usage[reading.vendor] = VendorUsage(reading) }
    }

    /// Checks every vendor that is on, now and then every interval.
    private func start() {
        schedule?.cancel()
        schedule = nil
        guard vendors.contains(where: { readers[$0] != nil }) else { return }
        checkAll()
        let interval = interval
        schedule = Task { [weak self] in
            // A wait can end just before Usage is turned off and resume after it, so cancellation is read again.
            while (try? await Task.sleep(for: interval)) != nil, !Task.isCancelled {
                // Held only for a moment, so the monitor can go away between two checks.
                guard let self else { return }
                checkAll()
            }
        }
    }

    private func stop() {
        schedule?.cancel()
        schedule = nil
        for check in checks.values { check.cancel() }
        checks = [:]
        usage = [:]
        checkedAt = nil
        isRefreshing = false
        clearAcknowledgement()
    }

    private func checkAll() {
        for vendor in vendors { check(vendor) }
    }

    /// Asks one vendor's tool, unless it is being asked already.
    private func check(_ vendor: UsageVendor) {
        guard checks[vendor] == nil, let reader = readers[vendor] else { return }
        checks[vendor] = Task { [weak self] in
            // Usage can be turned off before the check gets its turn; the tool must not run then.
            guard !Task.isCancelled else { return }
            let reading = await Self.read(reader)
            // Cancelled when its vendor or Usage was turned off, and then nothing is shown.
            guard !Task.isCancelled, let self else { return }
            take(reading ?? UsageReading(vendor: vendor, state: .notAnswering, readAt: Date()))
            checks[vendor] = nil
            checkedAt = Date()
            notify(vendor)
            endIfDone()
        }
    }

    /// Asks to send notifications, then gives the alerts that came up while the user hadn't answered.
    private func askPermission() {
        guard let notifier else { return }
        openQuestions += 1
        notifier.requestPermission { [weak self] isAllowed in
            guard let self else { return }
            openQuestions -= 1
            if isAllowed { for vendor in usage.keys { notify(vendor) } }
        }
    }

    /// Posts the alerts a vendor's latest check makes due. One counts as given, and is saved as such, only once macOS
    /// took it; any other stays due for the next check.
    private func notify(_ vendor: UsageVendor) {
        guard let notifier, openQuestions == 0, let known = usage[vendor] else { return }
        let now = Date()
        var due: [UsageAlert] = []
        updateAlerts { due = $0.due(for: known, at: now, pending: pending) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        pending += due
        for alert in due {
            let text = UsageNotificationText(alert, now: now, calendar: calendar, style: .current)
            notifier.post(text, opening: .usage) { [weak self] isSent in
                guard let self else { return }
                if let index = pending.firstIndex(of: alert) { pending.remove(at: index) }
                if isSent { updateAlerts { $0.record(alert, at: now) } }
            }
        }
    }

    /// Changes the alerts already given, and saves them if they did change.
    private func updateAlerts(_ change: (inout UsageAlerts) -> Void) {
        var changed = alerts
        change(&changed)
        guard changed != alerts else { return }
        alerts = changed
        defaults.set(try? JSONEncoder().encode(alerts), forKey: "usageAlerts")
    }

    /// Runs a reader off the main thread.
    nonisolated private static func read(_ reader: any UsageReader) async -> UsageReading? {
        try? await reader.read()
    }

    /// Acknowledges a refresh the user asked for once its last check has ended.
    private func endIfDone() {
        guard checks.isEmpty, isRefreshing else { return }
        isRefreshing = false
        justRefreshed = true
        acknowledgement = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            self?.justRefreshed = false
        }
    }

    private func clearAcknowledgement() {
        acknowledgement?.cancel()
        justRefreshed = false
    }
}
