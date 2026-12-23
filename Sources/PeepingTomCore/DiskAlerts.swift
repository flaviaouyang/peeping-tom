import Foundation

/// Something to tell the user about, at most once a day.
public struct DiskAlert: Equatable, Sendable {
    /// What the alert is about.
    public enum Subject: Equatable, Sendable {
        /// One program's writes in the last hour.
        case program(String)
        /// The whole disk's writes in the last hour.
        case diskHour
        /// The whole disk's writes in the last 24 hours.
        case diskDay
    }

    /// What the alert is about.
    public var subject: Subject
    /// Bytes written in the alert's window.
    public var bytes: UInt64
    /// A known cause of some or all of a program's bytes, or nil when none was found.
    public var cause: DiskCause?
    /// About when a program's writes began within the last hour, or nil when unknown or for the whole disk.
    public var since: Date?

    /// Whether the known cause can account for all the bytes, so the writes are probably harmless.
    public var isExplained: Bool { cause.map { $0.size >= bytes } ?? false }

    /// Identifies the alert for the once-a-day limit. An explained alert has its own key, so it can't hide a later
    /// one that nothing accounts for.
    var key: String {
        switch subject {
        case .program(let name): isExplained ? "process:\(name):explained" : "process:\(name)"
        case .diskHour: Self.hourKey
        case .diskDay: Self.dayKey
        }
    }

    static let hourKey = "device:hour"
    static let dayKey = "device:day"
}

/// What earlier judgements leave for the next ones.
struct DiskAlertLedger: Codable, Equatable, Sendable {
    /// A program's writes that a known cause accounted for in full.
    struct Explanation: Codable, Equatable, Sendable {
        var date: Date
        var bytes: UInt64
        var cause: DiskCause
    }

    /// When each alert key was last given.
    var alerted: [String: Date] = [:]
    /// The last full explanation of each program's writes.
    var explained: [String: Explanation] = [:]
    /// The limits of the last judgement, or nil in a history saved before they could be changed.
    var limits: DiskLimits?

    /// Forgets the alerts given for a limit that has been raised since, so that reaching the new one is told too.
    ///
    /// - Parameter limits: The limits now.
    mutating func adopt(_ limits: DiskLimits) {
        let earlier = self.limits ?? .standard
        alerted = alerted.filter { key, _ in
            let limit: DiskLimit =
                switch key {
                case DiskAlert.hourKey: .diskHour
                case DiskAlert.dayKey: .diskDay
                default: .programHour
                }
            return limits[limit] <= earlier[limit]
        }
        self.limits = limits
    }
}

/// The state of the disk, and the alerts to give now.
public struct DiskReport: Equatable, Sendable {
    /// The day added up.
    public var summary: DiskSummary
    /// The alerts to show now, programs first.
    public var alerts: [DiskAlert]
}

extension DiskHistory {
    /// How long the same alert stays quiet.
    private static let alertInterval: TimeInterval = 24 * 3_600
    /// How long explained writes stay in the hourly total.
    private static let explanationInterval: TimeInterval = 3_600

    /// Looks for known causes of the writes that are due a judgement. Changes nothing.
    ///
    /// - Parameters:
    ///   - now: The time of the judgement.
    ///   - limits: The amounts that call for attention.
    ///   - finder: Looks for one program's cause; a failing check counts as no cause.
    /// - Returns: The causes found, by program.
    func causes(
        at now: Date, limits: DiskLimits = .standard, from finder: any DiskCauseFinding
    ) async -> [String: DiskCause] {
        guard canAlert(at: now) else { return [:] }
        // The oldest sample in the hour covers writes from up to one interval before it.
        let since = now - Self.explanationInterval - Self.maximumInterval
        var causes: [String: DiskCause] = [:]
        for writer in DiskSummary(history: self, now: now, limits: limits).offenders {
            causes[writer.name] = try? await finder.cause(of: writer.name, since: since)
        }
        return causes
    }

    /// Whether the latest sample is neither a first reading nor follows a gap.
    private func canAlert(at now: Date) -> Bool { samples.last { $0.end <= now }?.programs != nil }

    /// Adds up the day and decides which alerts are due. Records them, so save the history afterwards. No alert is
    /// due when the latest sample is a first reading or follows a gap.
    ///
    /// - Parameters:
    ///   - now: The time of the judgement.
    ///   - limits: The amounts that call for attention.
    ///   - causes: The known causes of programs' writes, by program.
    /// - Returns: The report.
    public mutating func judge(
        at now: Date, limits: DiskLimits = .standard, causes: [String: DiskCause]
    ) -> DiskReport {
        var summary = DiskSummary(history: self, now: now, limits: limits)
        var ledger = ledger ?? DiskAlertLedger()
        ledger.adopt(limits)
        ledger.alerted = ledger.alerted.filter { (now - Self.alertInterval...now).contains($0.value) }
        ledger.explained = ledger.explained.filter {
            (now - Self.explanationInterval...now).contains($0.value.date)
        }

        var alerts: [DiskAlert] = []
        if canAlert(at: now) {
            for writer in summary.offenders {
                let alert = DiskAlert(
                    subject: .program(writer.name), bytes: writer.hourBytes,
                    cause: causes[writer.name], since: writer.since)
                if writer.name == summary.spike?.program { summary.spike?.cause = alert.cause }
                if alert.isExplained, let cause = alert.cause {
                    ledger.explained[writer.name] = .init(date: now, bytes: alert.bytes, cause: cause)
                } else if let earlier = ledger.explained[writer.name], alert.bytes <= earlier.bytes {
                    // The same writes, with their evidence gone, for example because Docker has quit.
                    if writer.name == summary.spike?.program { summary.spike?.cause = earlier.cause }
                    continue
                }
                alerts.append(alert)
            }
            if summary.exceeded.contains(.diskHour) {
                alerts.append(DiskAlert(subject: .diskHour, bytes: summary.hourBytes))
            }
            if summary.exceeded.contains(.diskDay) {
                alerts.append(DiskAlert(subject: .diskDay, bytes: summary.dayBytes))
            }
        }

        alerts = alerts.filter { ledger.alerted[$0.key] == nil }
        for alert in alerts { ledger.alerted[alert.key] = now }
        self.ledger = ledger
        return DiskReport(summary: summary, alerts: alerts)
    }
}
