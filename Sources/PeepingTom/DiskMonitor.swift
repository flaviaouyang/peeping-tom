import Foundation
import Observation
import PeepingTomCore

/// The Disk part: its switch, a sample every five minutes while it is on, and what the last one showed.
@MainActor
@Observable
final class DiskMonitor {
    /// What the Disk page has to show.
    enum State: Equatable {
        /// On, with fewer than two readings, so no amounts yet.
        case collecting
        /// The last day of writes.
        case ready(DiskSummary)
        /// The last reading failed.
        case unreadable
    }

    /// Whether Disk is on; saved across launches, and off until the user turns it on.
    private(set) var isOn: Bool
    /// The amounts that call for attention; saved, and applied with a new check at once when they change.
    var limits: DiskLimits {
        didSet {
            guard limits != oldValue else { return }
            limits.save(to: defaults)
            if isSampling { start() }
        }
    }
    /// What the page shows while Disk is on.
    private(set) var state = State.collecting
    /// When the last check ended, or nil before one has.
    private(set) var checkedAt: Date?
    /// Whether a check the user asked for is in progress.
    private(set) var isRefreshing = false
    /// Set for a moment after a check the user asked for, so the footer can say it happened.
    private(set) var justRefreshed = false

    /// The time between two samples.
    static let interval = Duration.seconds(300)

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeRecorder: (@Sendable () -> DiskRecorder)?
    @ObservationIgnored private let interval: Duration
    /// Where alerts go; the app delegate sets it in a real app, so tests and snapshots never touch the system's.
    @ObservationIgnored var notifier: (any Notifier)?
    /// Made once, when first needed, so no two recorders ever write the same file.
    @ObservationIgnored private var recorder: Task<DiskRecorder, Never>?
    @ObservationIgnored private var sampling: Task<Void, Never>?
    /// Clears `justRefreshed`.
    @ObservationIgnored private var acknowledgement: Task<Void, Never>?
    @ObservationIgnored private var isChecking = false

    /// Creates the monitor. When Disk was left on, sampling waits for `startIfNeeded()`.
    ///
    /// - Parameters:
    ///   - defaults: Where the switch is saved.
    ///   - makeRecorder: Makes the recorder, off the main thread since it reads the saved history; nil never
    ///     samples, for snapshots and tests.
    ///   - interval: The time between two samples.
    init(
        defaults: UserDefaults, makeRecorder: (@Sendable () -> DiskRecorder)?,
        interval: Duration = DiskMonitor.interval
    ) {
        self.defaults = defaults
        self.makeRecorder = makeRecorder
        self.interval = interval
        isOn = defaults.bool(forKey: "showsDisk")
        limits = DiskLimits(defaults: defaults)
    }

    deinit { sampling?.cancel() }

    /// How the Disk tab is coloured.
    var tone: PartTone {
        guard isOn, case .ready(let summary) = state else { return .none }
        return summary.needsAttention ? .attention : .well
    }

    /// Whether a sampling task is scheduled.
    var isSampling: Bool { sampling != nil }

    /// Starts sampling when Disk was left on. Call it at launch once `notifier` is set: an alert from an earlier check
    /// would count as given without being shown.
    func startIfNeeded() {
        if isOn, !isSampling { start() }
    }

    /// Turns Disk on, which samples at once and then every interval, or off, which stops sampling at once.
    ///
    /// - Parameter isOn: Whether Disk should be on.
    func setOn(_ isOn: Bool) {
        guard isOn != self.isOn else { return }
        self.isOn = isOn
        defaults.set(isOn, forKey: "showsDisk")
        if isOn {
            notifier?.requestPermission { _ in }
            start()
        } else {
            stop()
            state = .collecting
            checkedAt = nil
        }
    }

    /// Samples now, for a refresh the user asked for; the next sample is an interval later. Does nothing while Disk
    /// is off.
    func refresh() {
        guard isOn, makeRecorder != nil else { return }
        isRefreshing = true
        clearAcknowledgement()
        // A sample already under way answers the refresh.
        if !isChecking { start() }
    }

    /// Shows a state directly; snapshots use it, since they never sample.
    ///
    /// - Parameters:
    ///   - state: The state.
    ///   - moment: When it was read.
    func show(_ state: State, at moment: Date) {
        self.state = state
        checkedAt = moment
    }

    private func start() {
        guard let makeRecorder else { return }
        sampling?.cancel()
        let recorder = recorder ?? Task.detached(priority: .utility) { makeRecorder() }
        self.recorder = recorder
        let interval = interval
        isChecking = true
        sampling = Task { [weak self] in
            let recorder = await recorder.value
            while !Task.isCancelled {
                // Held only during the check, so the monitor can go away between two.
                guard await self?.check(recorder) != nil else { return }
                guard (try? await Task.sleep(for: interval)) != nil else { return }
            }
        }
    }

    private func stop() {
        sampling?.cancel()
        sampling = nil
        isChecking = false
        isRefreshing = false
        clearAcknowledgement()
    }

    private func acknowledge() {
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

    /// Takes one sample and shows it, unless sampling was stopped meanwhile.
    private func check(_ recorder: DiskRecorder) async {
        guard !Task.isCancelled else { return }
        isChecking = true
        let limits = limits
        let (result, alerts) = await Self.sample(recorder, limits)
        guard !Task.isCancelled else { return }
        show(result, at: Date())
        notify(alerts, limits)
        isChecking = false
        if isRefreshing { acknowledge() }
        isRefreshing = false
    }

    private func notify(_ alerts: [DiskAlert], _ limits: DiskLimits) {
        guard let notifier else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        for alert in alerts {
            let text = DiskNotificationText(alert, limits: limits, calendar: calendar, style: .current)
            notifier.post(text, opening: .disk) { _ in }
        }
    }

    private static func sample(_ recorder: DiskRecorder, _ limits: DiskLimits) async -> (State, [DiskAlert]) {
        do {
            try await recorder.sample()
        } catch let error as DiskReadError {
            NSLog("Peeping Tom couldn't read the disk's writes: %@", "\(error)")
            return (.unreadable, [])
        } catch is CancellationError {
            return (.collecting, [])
        } catch {
            // Only saving failed: the recorder still holds the new sample.
            NSLog("Peeping Tom couldn't save the disk history: %@", "\(error)")
        }
        // Judging fails only when it is cancelled, and then nothing is shown.
        guard let report = try? await recorder.judge(by: limits) else { return (.collecting, []) }
        return (report.summary.hasReadings ? .ready(report.summary) : .collecting, report.alerts)
    }
}

/// How a part is doing, which colours its tab.
enum PartTone {
    /// Always for Jobs, which never changes colour.
    case plain
    /// On, with nothing unusual.
    case well
    /// On, with something over a limit.
    case attention
    /// Off, not read yet or unreadable.
    case none
}
