import Foundation

/// What the Usage page shows for one vendor.
public struct UsageCard: Equatable, Sendable {
    /// What is wrong, and what the user can do about it.
    public struct Note: Equatable, Sendable {
        /// What is wrong.
        public var what: String
        /// What to do, or nil when there is nothing to do.
        public var todo: String?
    }

    /// One limit with its bar.
    public struct Limit: Equatable, Sendable {
        /// Its name.
        public var name: String
        /// How much is used, from 0 to 100, for the bar.
        public var usedPercent: Double
        /// How much is used: "27%".
        public var used: String
        /// How much of its window has gone by, from 0 to 1, or nil when unknown.
        public var elapsed: Double?
        /// How long until it starts again, or nil when unknown.
        public var left: String?
        /// Whether it is nearly used up.
        public var needsAttention: Bool
    }

    /// A name and a value, with a muted word on the value.
    public struct Fact: Equatable, Sendable {
        /// What it is about.
        public var name: String
        /// A word on the value, or nil.
        public var detail: String?
        /// The value.
        public var value: String
    }

    /// A line of the card.
    public enum Line: Equatable, Sendable {
        /// A limit whose use is known.
        case limit(Limit)
        /// Anything else.
        case fact(Fact)
    }

    /// The limit resets: one line, which opens the list of them.
    public struct Resets: Equatable, Sendable {
        /// One reset in the list.
        public struct Item: Equatable, Sendable {
            /// Its name.
            public var title: String
            /// When it expires, or nil when unknown.
            public var expires: String?
            /// What it refills, or nil when unknown.
            public var refills: String?
            /// Whether it is about to expire.
            public var needsAttention: Bool
        }

        /// How many are left, or "unknown".
        public var value: String
        /// When the first expires or why the number is unknown, for the closed line.
        public var detail: String?
        /// Whether one is about to expire.
        public var needsAttention: Bool
        /// How to make an unknown number known, or nil.
        public var hint: String?
        /// The resets one by one.
        public var items: [Item]
        /// Where and when they were read, or nil when that is with everything else.
        public var source: String?

        /// Whether the line has anything to open.
        public var canOpen: Bool { !items.isEmpty || source != nil }
    }

    /// Whose usage it is.
    public var vendor: UsageVendor
    /// The plan, or the state when there is no plan to show; nil when the plan is unknown.
    public var label: String?
    /// What is wrong, or nil.
    public var note: Note?
    /// The limits.
    public var lines: [Line]
    /// The limit resets, or nil when the vendor has none.
    public var resets: Resets?
    /// The tokens used, or empty when unknown.
    public var tokens: [Fact]

    /// Words what is known of a vendor.
    ///
    /// - Parameters:
    ///   - vendor: The vendor.
    ///   - usage: What is known of it, or nil before its first check ends.
    ///   - now: The current time.
    ///   - calendar: Supplies the time zone.
    ///   - clock: How times read.
    public init(vendor: UsageVendor, usage: VendorUsage?, now: Date, calendar: Calendar, clock: ClockStyle) {
        self.vendor = vendor
        lines = []
        tokens = []
        let tool = UsageText.tool(vendor)
        guard let usage else {
            label = "checking"
            note = Note(what: "Asking \(tool)\u{2026}")
            return
        }
        let state = usage.latest.state
        let shown = usage.shown
        label = shown == nil ? Self.word(state) : shown?.plan
        note = Self.note(state, tool: tool)
        if state != .ready, let shown, let what = note?.what {
            let date = UsageText.date(shown.readAt, now: now, calendar: calendar, style: clock)
            note?.what = "Last read \(date). \(what)"
        }
        if let shown {
            lines = shown.limits.ordered.map { Self.line($0, of: vendor, now: now) }
            if state == .ready {
                if lines.isEmpty { note = Note(what: "\(tool) gave no limits.") }
                if let history = shown.tokens { tokens = Self.tokens(history, now: now, calendar: calendar) }
            }
        }
        // Antigravity has no limit resets. The other tools can't say anything of them before they are signed in, but
        // Claude's come from Claude Desktop.
        if vendor != .antigravity, shown != nil || (vendor == .claude && state == .signedOut) {
            let reading = shown ?? usage.latest
            resets = Self.resets(
                reading.resets, of: vendor, checkedAt: reading.readAt, now: now, calendar: calendar, clock: clock)
        }
    }

    /// The state in the plan's place.
    private static func word(_ state: UsageState) -> String? {
        switch state {
        case .ready: nil
        case .notInstalled: "not installed"
        case .signedOut: "signed out"
        case .notAnswering: "not answering"
        case .outOfDate: "out of date"
        }
    }

    private static func note(_ state: UsageState, tool: String) -> Note? {
        switch state {
        case .ready: nil
        case .notInstalled:
            Note(what: "\(tool) isn\u{2019}t on this Mac.", todo: "Install it, or turn it off in Settings.")
        case .signedOut: Note(what: "\(tool) is signed out.", todo: "Sign in there to see your limits.")
        case .notAnswering:
            Note(what: "\(tool) isn\u{2019}t answering.", todo: "Open \(tool) to check that it works.")
        case .outOfDate:
            Note(what: "\(tool)\u{2019}s answer can\u{2019}t be read.", todo: "Update \(tool) or Peeping Tom.")
        }
    }

    private static func line(_ limit: UsageLimit, of vendor: UsageVendor, now: Date) -> Line {
        let name = UsageText.limit(limit, of: vendor)
        if limit.hasReset(at: now) { return .fact(Fact(name: name, detail: "has reset since", value: "unknown")) }
        guard let usedPercent = limit.usedPercent, let whole = limit.wholePercent else {
            return .fact(Fact(name: name, value: "unknown"))
        }
        return .limit(
            Limit(
                name: name, usedPercent: usedPercent, used: "\(whole)%", elapsed: limit.elapsedShare(at: now),
                left: limit.resetsAt.map { UsageText.timeLeft(until: $0, now: now) },
                needsAttention: limit.needsAttention(at: now)))
    }

    private static func tokens(_ history: TokenHistory, now: Date, calendar: Calendar) -> [Fact] {
        [("Today", 1, 0), ("Yesterday", 1, 1), ("Last 30 days", 30, 0)].map { name, count, daysAgo in
            let total = history.total(
                ofDays: count, endingDaysAgo: daysAgo, now: now, timeZone: calendar.timeZone)
            return Fact(name: name, value: UsageText.tokens(total))
        }
    }

    private static func resets(
        _ resets: LimitResets?, of vendor: UsageVendor, checkedAt: Date, now: Date, calendar: Calendar,
        clock: ClockStyle
    ) -> Resets {
        guard let resets else {
            let isClaude = vendor == .claude
            return Resets(
                value: "unknown", detail: isClaude ? "no reading found" : nil, needsAttention: false,
                hint: isClaude ? "In Claude Desktop, open Settings, then Usage." : nil, items: [])
        }
        let count = resets.count(at: now, checkedAt: checkedAt)
        let usable = resets.usable(at: now)
        let first = usable.first?.expiresAt.map { UsageText.date($0, now: now, calendar: calendar) }
        return Resets(
            value: count.map { "\($0) left" } ?? "unknown",
            detail: first.map { count == 1 ? "expires \($0)" : "first expires \($0)" },
            needsAttention: resets.needsAttention(at: now),
            items: usable.map { reset in
                let title = reset.title ?? "Limit reset"
                return Resets.Item(
                    title: reset.resetsLeft.map { $0 > 1 ? "\(title), \($0) left" : title } ?? title,
                    expires: reset.expiresAt.map {
                        "expires \(UsageText.date($0, now: now, calendar: calendar, style: clock))"
                    },
                    refills: reset.clears.flatMap(UsageText.refills), needsAttention: reset.needsAttention(at: now))
            },
            source: resets.readAt.map {
                let date = UsageText.date($0, now: now, calendar: calendar, style: clock)
                return "Read \(date)\(vendor == .claude ? ", from Claude Desktop" : "")"
            })
    }
}
