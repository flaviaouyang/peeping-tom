import Foundation

/// Something to tell the user about a vendor's usage, at most once per window or reset.
public struct UsageAlert: Equatable, Sendable {
    /// What the alert is about.
    public enum Subject: Equatable, Sendable {
        /// A limit that is nearly used up.
        case limit(UsageLimit)
        /// A reset about to expire, and when the vendor gave it, or nil when that is when the reading was taken.
        case reset(LimitResets.Reset, readAt: Date?)
    }

    /// Whose usage it is.
    public var vendor: UsageVendor
    /// What the alert is about.
    public var subject: Subject

    /// Creates an alert.
    ///
    /// - Parameters:
    ///   - vendor: Whose usage it is.
    ///   - subject: What the alert is about.
    public init(vendor: UsageVendor, subject: Subject) {
        self.vendor = vendor
        self.subject = subject
    }
}

/// The alerts already given, so none is given twice. Save it across launches. An alert counts as given only once it is
/// recorded, so one that couldn't be sent stays due.
public struct UsageAlerts: Codable, Equatable, Sendable {
    /// How far a vendor's time for the same window or reset may move from one check to the next.
    public static let jitter: TimeInterval = 300
    /// How long a limit with no known end or window length stays quiet: the longest window.
    private static let longestWindow: TimeInterval = 7 * 86_400

    private struct Sent: Codable, Equatable, Sendable {
        /// The limit or reset, without its time.
        var key: String
        /// When its window ends or it expires, or nil when the vendor didn't say.
        var ends: Date?
        /// When the record may be forgotten.
        var until: Date

        init(_ alert: UsageAlert, at now: Date) {
            switch alert.subject {
            case .limit(let limit):
                key = "limit:\(alert.vendor.rawValue):\(limit.window.rawValue):\(limit.scope ?? "")"
                ends = limit.resetsAt
                until = ends.map { $0 + jitter } ?? now + (limit.windowDuration ?? longestWindow)
            case .reset(let reset, _):
                key = "reset:\(alert.vendor.rawValue):\(reset.title ?? "")"
                ends = reset.expiresAt
                until = (ends ?? now) + jitter
            }
        }

        /// Whether both are about the same window or reset. An end unknown on either side can't tell two apart.
        func matches(_ other: Sent) -> Bool {
            guard key == other.key else { return false }
            guard let ends, let otherEnds = other.ends else { return true }
            return abs(ends.timeIntervalSince(otherEnds)) <= jitter
        }
    }

    private var sent: [Sent] = []

    /// Starts with no alert given.
    public init() {}

    /// Decides which alerts are due for one vendor. Forgets the records that have expired.
    ///
    /// - Parameters:
    ///   - usage: What is known of the vendor.
    ///   - now: The current time.
    ///   - pending: Alerts being sent, which are not due again meanwhile.
    /// - Returns: The alerts to give now, limits first. Record each one that was given.
    public mutating func due(for usage: VendorUsage, at now: Date, pending: [UsageAlert] = []) -> [UsageAlert] {
        sent.removeAll { $0.until < now }
        let vendor = usage.latest.vendor
        var alerts: [UsageAlert] = []
        for limit in usage.shown?.limits.ordered ?? [] {
            let alert = UsageAlert(vendor: vendor, subject: .limit(limit))
            let isDue = limit.needsAttention(at: now)
            if limit.usedPercent != nil { follow(Sent(alert, at: now), needsAttention: isDue) }
            if isDue { alerts.append(alert) }
        }
        // As on the page, Claude's resets are known even while its tool is signed out.
        if let resets = (usage.shown ?? usage.latest).resets {
            alerts += resets.usable(at: now).filter { $0.needsAttention(at: now) }
                .map { UsageAlert(vendor: vendor, subject: .reset($0, readAt: resets.readAt)) }
        }
        var given = self
        for alert in pending { given.record(alert, at: now) }
        return alerts.filter { given.record($0, at: now) }
    }

    /// Records an alert as given.
    ///
    /// - Parameters:
    ///   - alert: The alert.
    ///   - now: The current time.
    /// - Returns: Whether it was new.
    @discardableResult public mutating func record(_ alert: UsageAlert, at now: Date) -> Bool {
        let record = Sent(alert, at: now)
        guard !sent.contains(where: record.matches) else { return false }
        sent.append(record)
        return true
    }

    /// Keeps the record of a limit whose end was unknown up to date with a new reading. Records with an end stay as
    /// they are, so times either side of the first one match.
    private mutating func follow(_ reading: Sent, needsAttention: Bool) {
        guard let index = sent.firstIndex(where: reading.matches), sent[index].ends == nil else { return }
        if !needsAttention {
            // Without an end, only the use going down shows that a new window has started.
            sent.remove(at: index)
        } else if reading.ends != nil {
            sent[index] = reading
        }
    }
}
