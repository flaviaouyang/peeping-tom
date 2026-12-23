import Foundation

extension UsageLimit {
    /// The share of a limit, in percent, from which it needs attention.
    public static let attentionPercent = 90

    /// How much is used in whole percent, or nil when unknown. Rounded down, so 90% never shows before it is reached.
    public var wholePercent: Int? {
        // The small addition undoes the rounding of a share worked out from what remains, such as 28.999999999999996.
        usedPercent.map { Int((min(max($0, 0), 100) + 1e-6).rounded(.down)) }
    }

    /// Whether its window has ended since it was read, so what is used now is unknown.
    ///
    /// - Parameter now: The current time.
    /// - Returns: Whether it started again.
    public func hasReset(at now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }

    /// Whether at least ``attentionPercent`` of it is used.
    ///
    /// - Parameter now: The current time.
    /// - Returns: Whether it needs attention; a limit that has reset since doesn't.
    public func needsAttention(at now: Date) -> Bool {
        !hasReset(at: now) && (wholePercent ?? 0) >= Self.attentionPercent
    }

    /// How much of its window has gone by, from 0 to 1, or nil when unknown.
    ///
    /// - Parameter now: The current time.
    /// - Returns: The share.
    public func elapsedShare(at now: Date) -> Double? {
        guard let resetsAt, let windowDuration, windowDuration > 0 else { return nil }
        return min(max(1 - resetsAt.timeIntervalSince(now) / windowDuration, 0), 1)
    }
}

extension [UsageLimit] {
    /// The limits with those of the same models together, in the vendor's order, and in each the short window before
    /// the week.
    public var ordered: [UsageLimit] {
        let scopes = reduce(into: [String?]()) { if !$0.contains($1.scope) { $0.append($1.scope) } }
        return scopes.flatMap { scope in
            let group = filter { $0.scope == scope }
            return group.filter { $0.window == .session } + group.filter { $0.window == .weekly }
        }
    }
}

extension LimitResets {
    /// How long before a reset expires it needs attention.
    public static let expiryNotice: TimeInterval = 3 * 86_400

    /// The resets that can still be used, the first to expire first; empty when the vendor listed none.
    ///
    /// - Parameter now: The current time.
    /// - Returns: The resets.
    public func usable(at now: Date) -> [Reset] {
        (resets ?? []).filter { $0.isLeft && ($0.expiresAt ?? .distantFuture) > now }
            .sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }

    /// How many are left now: the vendor's count without those that expired after it was given.
    ///
    /// - Parameters:
    ///   - now: The current time.
    ///   - checkedAt: When the reading was taken, for resets without a date of their own.
    /// - Returns: The number, or nil when unknown.
    public func count(at now: Date, checkedAt: Date) -> Int? {
        guard let availableCount else { return nil }
        let countedAt = readAt ?? checkedAt
        let expired = (resets ?? []).filter { reset in
            guard reset.isLeft, let expiresAt = reset.expiresAt, expiresAt <= now else { return false }
            // A count per reset means the total was added up from the list, whatever had expired by then.
            return reset.resetsLeft != nil || expiresAt > countedAt
        }
        return max(availableCount - expired.reduce(0) { $0 + ($1.resetsLeft ?? 1) }, 0)
    }

    /// Whether a reset that can still be used expires within ``expiryNotice``.
    ///
    /// - Parameter now: The current time.
    /// - Returns: Whether one needs attention.
    public func needsAttention(at now: Date) -> Bool {
        usable(at: now).first?.needsAttention(at: now) ?? false
    }
}

extension LimitResets.Reset {
    /// Whether it expires within ``LimitResets/expiryNotice``.
    ///
    /// - Parameter now: The current time.
    /// - Returns: Whether it needs attention.
    public func needsAttention(at now: Date) -> Bool {
        expiresAt.map { $0.timeIntervalSince(now) <= LimitResets.expiryNotice } ?? false
    }

    /// Whether it hasn't been used, as far as the vendor says.
    fileprivate var isLeft: Bool {
        resetsLeft != 0 && (status.map { $0.lowercased() == "available" } ?? true)
    }
}

/// What is known of one vendor's usage: how the last check ended, and the last reading that still says something.
public struct VendorUsage: Equatable, Sendable {
    /// What the last check found.
    public private(set) var latest: UsageReading
    /// The reading to show limits from: the last one that worked, or nil when there is none, or when the tool has
    /// since been removed or signed out.
    public private(set) var shown: UsageReading?

    /// Starts with a first check.
    ///
    /// - Parameter reading: What it found.
    public init(_ reading: UsageReading) {
        latest = reading
        shown = reading.state == .ready ? reading : nil
    }

    /// Takes in a newer check.
    ///
    /// - Parameter reading: What it found.
    public mutating func update(with reading: UsageReading) {
        latest = reading
        switch reading.state {
        case .ready: shown = reading
        case .notInstalled, .signedOut: shown = nil
        case .notAnswering, .outOfDate: break
        }
    }

    /// Whether a limit is nearly used up or a reset about to expire.
    ///
    /// - Parameter now: The current time.
    /// - Returns: Whether the vendor needs attention.
    public func needsAttention(at now: Date) -> Bool {
        (shown?.limits.contains { $0.needsAttention(at: now) } ?? false)
            || ((shown ?? latest).resets?.needsAttention(at: now) ?? false)
    }
}

/// How the vendors are doing together.
public enum UsageStanding: Sendable {
    /// No vendor could be read.
    case unread
    /// At least one vendor could be read, and nothing needs attention.
    case well
    /// A limit is nearly used up or a reset is about to expire.
    case attention

    /// Judges the vendors that are turned on.
    ///
    /// - Parameters:
    ///   - vendors: What is known of each.
    ///   - now: The current time.
    public init(_ vendors: some Collection<VendorUsage>, at now: Date) {
        guard vendors.contains(where: { $0.latest.state == .ready }) else {
            self = .unread
            return
        }
        self = vendors.contains { $0.needsAttention(at: now) } ? .attention : .well
    }
}
