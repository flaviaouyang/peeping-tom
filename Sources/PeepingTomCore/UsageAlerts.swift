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

/// The alerts already given, so none is given twice. Save it across launches.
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
    }

    private var sent: [Sent] = []

    /// Starts with no alert given.
    public init() {}

    /// Decides which alerts are due for one vendor, and records them as given. Forgets the records that have expired.
    ///
    /// - Parameters:
    ///   - usage: What is known of the vendor.
    ///   - now: The current time.
    /// - Returns: The alerts to give now, limits first.
    public mutating func judge(_ usage: VendorUsage, at now: Date) -> [UsageAlert] {
        sent.removeAll { $0.until < now }
        let vendor = usage.latest.vendor
        var alerts: [UsageAlert] = []
        for limit in usage.shown?.limits.ordered ?? [] where isDue(limit, of: vendor, at: now) {
            alerts.append(UsageAlert(vendor: vendor, subject: .limit(limit)))
        }
        // As on the page, Claude's resets are known even while its tool is signed out.
        if let resets = (usage.shown ?? usage.latest).resets {
            for reset in resets.usable(at: now) where isDue(reset, of: vendor, at: now) {
                alerts.append(UsageAlert(vendor: vendor, subject: .reset(reset, readAt: resets.readAt)))
            }
        }
        return alerts
    }

    private mutating func isDue(_ limit: UsageLimit, of vendor: UsageVendor, at now: Date) -> Bool {
        let key = "limit:\(vendor.rawValue):\(limit.window.rawValue):\(limit.scope ?? "")"
        // Another end than the recorded one is another window. An unknown end on either side can't tell them apart.
        let index = sent.firstIndex { record in
            guard record.key == key else { return false }
            guard let ends = record.ends, let resetsAt = limit.resetsAt else { return true }
            return abs(resetsAt.timeIntervalSince(ends)) <= Self.jitter
        }
        guard limit.needsAttention(at: now) else {
            // Without an end, only the use going down shows that a new window has started.
            if let index, sent[index].ends == nil, limit.usedPercent != nil { sent.remove(at: index) }
            return false
        }
        let until =
            limit.resetsAt.map { $0 + Self.jitter } ?? now + (limit.windowDuration ?? Self.longestWindow)
        guard let index else {
            sent.append(Sent(key: key, ends: limit.resetsAt, until: until))
            return true
        }
        // The first end stays, so times either side of it match; one that was unknown is taken now.
        if sent[index].ends == nil, limit.resetsAt != nil {
            sent[index] = Sent(key: key, ends: limit.resetsAt, until: until)
        }
        return false
    }

    private mutating func isDue(_ reset: LimitResets.Reset, of vendor: UsageVendor, at now: Date) -> Bool {
        guard let expiresAt = reset.expiresAt, expiresAt.timeIntervalSince(now) <= LimitResets.expiryNotice else {
            return false
        }
        let key = "reset:\(vendor.rawValue):\(reset.title ?? "")"
        let isSent = sent.contains { record in
            record.key == key && record.ends.map { abs(expiresAt.timeIntervalSince($0)) <= Self.jitter } == true
        }
        if !isSent { sent.append(Sent(key: key, ends: expiresAt, until: expiresAt + Self.jitter)) }
        return !isSent
    }
}
