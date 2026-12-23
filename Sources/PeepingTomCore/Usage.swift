import Foundation

/// A company whose AI plan the app can read the usage of.
public enum UsageVendor: String, CaseIterable, Codable, Sendable {
    /// Claude, through Claude Code.
    case claude
    /// Antigravity, through its `agy` command.
    case antigravity
    /// ChatGPT, through Codex.
    case chatGPT
}

/// How a check of a vendor's usage ended.
public enum UsageState: String, Codable, Sendable {
    /// The vendor's tool answered.
    case ready
    /// The vendor's tool isn't on this Mac.
    case notInstalled
    /// The tool is there, but not signed in to a plan.
    case signedOut
    /// The tool failed, took too long, or couldn't get the usage.
    case notAnswering
    /// The tool and this app don't understand each other, so one of them needs an update.
    case outOfDate
}

/// One limit of a plan, for example what may be used in a week.
public struct UsageLimit: Codable, Equatable, Sendable {
    /// Which window a limit counts over.
    public enum Window: String, Codable, Sendable {
        /// A few hours.
        case session
        /// A week.
        case weekly
    }

    /// Which window it counts over.
    public var window: Window
    /// The models it covers, such as `Fable` or `Gemini`, or nil when it covers the whole plan.
    public var scope: String?
    /// How much is used, from 0 to 100, or nil when unknown.
    public var usedPercent: Double?
    /// The length of its window in seconds, or nil when unknown.
    public var windowDuration: TimeInterval?
    /// When it starts again from 0, or nil when unknown or when its window hasn't started.
    public var resetsAt: Date?

    /// Creates a limit.
    ///
    /// - Parameters:
    ///   - window: Which window it counts over.
    ///   - scope: The models it covers, or nil for the whole plan.
    ///   - usedPercent: How much is used, from 0 to 100, or nil when unknown.
    ///   - windowDuration: The length of its window in seconds, or nil when unknown.
    ///   - resetsAt: When it starts again from 0, or nil when unknown.
    public init(
        window: Window, scope: String? = nil, usedPercent: Double?, windowDuration: TimeInterval?, resetsAt: Date?
    ) {
        self.window = window
        self.scope = scope
        self.usedPercent = usedPercent
        self.windowDuration = windowDuration
        self.resetsAt = resetsAt
    }
}

/// The limit resets a plan has left, which the user can spend to refill a limit early.
public struct LimitResets: Codable, Equatable, Sendable {
    /// One reset.
    public struct Reset: Codable, Equatable, Sendable {
        /// The vendor's name for it, or nil when unknown.
        public var title: String?
        /// The vendor's word for its state, such as `available`, or nil when unknown.
        public var status: String?
        /// When it can no longer be used, or nil when unknown or when it doesn't expire.
        public var expiresAt: Date?
        /// The vendor's words for the limits it refills, or nil when unknown.
        public var clears: [String]?
        /// Whether it could be used when it was read, or nil when unknown.
        public var usableNow: Bool?
        /// How many times it can still be used, or nil when unknown.
        public var resetsLeft: Int?

        /// Creates a reset.
        ///
        /// - Parameters:
        ///   - title: The vendor's name for it.
        ///   - status: The vendor's word for its state.
        ///   - expiresAt: When it can no longer be used.
        ///   - clears: The vendor's words for the limits it refills.
        ///   - usableNow: Whether it could be used when it was read.
        ///   - resetsLeft: How many times it can still be used.
        public init(
            title: String?, status: String?, expiresAt: Date?, clears: [String]? = nil, usableNow: Bool? = nil,
            resetsLeft: Int? = nil
        ) {
            self.title = title
            self.status = status
            self.expiresAt = expiresAt
            self.clears = clears
            self.usableNow = usableNow
            self.resetsLeft = resetsLeft
        }
    }

    /// How many are left, or nil when unknown.
    public var availableCount: Int?
    /// The resets one by one, or nil when unknown. The vendor may list fewer than are left.
    public var resets: [Reset]?
    /// When the vendor gave them, or nil when that is when the reading was taken.
    public var readAt: Date?

    /// Creates the resets left.
    ///
    /// - Parameters:
    ///   - availableCount: How many are left, or nil when unknown.
    ///   - resets: The resets one by one, or nil when unknown.
    ///   - readAt: When the vendor gave them, or nil when that is when the reading was taken.
    public init(availableCount: Int?, resets: [Reset]?, readAt: Date? = nil) {
        self.availableCount = availableCount
        self.resets = resets
        self.readAt = readAt
    }
}

/// The tokens used per day.
public struct TokenHistory: Codable, Equatable, Sendable {
    /// The tokens by day, written `yyyy-MM-dd`. A day without use is left out, as the vendor leaves it out.
    public var days: [String: Int]

    /// Creates a history.
    ///
    /// - Parameter days: The tokens by day, written `yyyy-MM-dd`.
    public init(days: [String: Int]) {
        self.days = days
    }

    /// Whether a text is a day that exists in the Gregorian calendar, written `yyyy-MM-dd`.
    static func isDay(_ text: String) -> Bool {
        guard let match = text.wholeMatch(of: #/([0-9]{4})-([0-9]{2})-([0-9]{2})/#) else { return false }
        return DateComponents(
            calendar: Calendar(identifier: .gregorian), year: Int(match.1), month: Int(match.2), day: Int(match.3)
        ).isValidDate
    }

    /// Adds up the days that end with a given one.
    ///
    /// - Parameters:
    ///   - count: How many days to add up.
    ///   - daysAgo: How many days before `now` the last of them is.
    ///   - now: The current time.
    ///   - timeZone: The time zone whose days count.
    /// - Returns: The tokens used in them.
    public func total(ofDays count: Int = 1, endingDaysAgo daysAgo: Int = 0, now: Date, timeZone: TimeZone = .current)
        -> Int
    {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return (daysAgo..<daysAgo + count).reduce(0) { total, offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: now) else { return total }
            let day = calendar.dateComponents([.year, .month, .day], from: date)
            let key = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
            return total + (days[key] ?? 0)
        }
    }
}

/// What one check of a vendor's usage found. Anything the vendor didn't say is nil, never 0.
public struct UsageReading: Codable, Equatable, Sendable {
    /// Whose usage it is.
    public var vendor: UsageVendor
    /// How the check ended. The rest is empty unless it is `ready`, but for Claude's resets, which don't need Claude
    /// Code to be signed in.
    public var state: UsageState
    /// When the check ended.
    public var readAt: Date
    /// The plan's name, such as `Max`, or nil when unknown.
    public var plan: String?
    /// The plan's limits, in the vendor's order.
    public var limits: [UsageLimit]
    /// The limit resets left, or nil when unknown.
    public var resets: LimitResets?
    /// The tokens used per day, or nil when unknown.
    public var tokens: TokenHistory?

    /// Creates a reading.
    ///
    /// - Parameters:
    ///   - vendor: Whose usage it is.
    ///   - state: How the check ended.
    ///   - readAt: When the check ended.
    ///   - plan: The plan's name, or nil when unknown.
    ///   - limits: The plan's limits.
    ///   - resets: The limit resets left, or nil when unknown.
    ///   - tokens: The tokens used per day, or nil when unknown.
    public init(
        vendor: UsageVendor, state: UsageState, readAt: Date, plan: String? = nil, limits: [UsageLimit] = [],
        resets: LimitResets? = nil, tokens: TokenHistory? = nil
    ) {
        self.vendor = vendor
        self.state = state
        self.readAt = readAt
        self.plan = plan
        self.limits = limits
        self.resets = resets
        self.tokens = tokens
    }
}

/// Reads one vendor's usage by asking the vendor's own tool, which goes online with its own sign-in.
public protocol UsageReader: Sendable {
    /// Checks the usage. Cancelling the task ends the tool.
    ///
    /// - Returns: What the check found; a failure is one of its states.
    /// - Throws: `CancellationError` when the task is cancelled.
    func read() async throws -> UsageReading
}
