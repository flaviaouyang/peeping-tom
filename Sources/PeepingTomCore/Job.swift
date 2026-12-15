import Foundation

/// Where a job is defined, which decides who runs it and whether Apple ships it.
public enum JobSource: String, CaseIterable, Sendable, Codable {
    case userAgent
    case globalAgent
    case globalDaemon
    case systemAgent
    case systemDaemon
    case cron

    /// Directory that holds this source's plists, or `nil` for cron.
    public var directory: URL? {
        switch self {
        case .userAgent:
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/LaunchAgents")
        case .globalAgent: URL(filePath: "/Library/LaunchAgents")
        case .globalDaemon: URL(filePath: "/Library/LaunchDaemons")
        case .systemAgent: URL(filePath: "/System/Library/LaunchAgents")
        case .systemDaemon: URL(filePath: "/System/Library/LaunchDaemons")
        case .cron: nil
        }
    }

    /// Whether the job runs in the system domain (as root) rather than the user's session.
    public var isDaemon: Bool { self == .globalDaemon || self == .systemDaemon }

    /// Whether Apple ships the job with macOS.
    public var isApple: Bool { self == .systemAgent || self == .systemDaemon }

    /// What kind of job this source holds, in a few words.
    public var kind: String {
        switch self {
        case .userAgent: "Launch agent for your account"
        case .globalAgent: "Launch agent for every user"
        case .globalDaemon: "Launch daemon, runs as root"
        case .systemAgent: "Apple's launch agent"
        case .systemDaemon: "Apple's launch daemon, runs as root"
        case .cron: "Cron job"
        }
    }
}

/// One reason a job starts.
public enum Trigger: Hashable, Sendable {
    /// Fires at wall-clock times (`StartCalendarInterval` or a cron line).
    case calendar(CalendarSchedule)
    /// Fires every N seconds from when it was loaded; the phase is unknown.
    case interval(seconds: Int)
    /// Starts when loaded: at login for agents, at boot for daemons.
    case atLoad
    /// Kept running, or restarted under conditions (`KeepAlive`).
    case keepAlive
    /// Starts when one of these paths changes (`WatchPaths`).
    case watchPaths([String])
    /// Starts while one of these directories is not empty (`QueueDirectories`).
    case queueDirectories([String])
    /// Starts when a volume is mounted (`StartOnMount`).
    case startOnMount
    /// Started by the system on request: a Mach service, socket or event.
    case onDemand
}

/// Live state that `launchctl` reports for a loaded job.
public struct JobStatus: Hashable, Sendable {
    /// Process ID while the job runs.
    public var pid: Int?
    /// Exit status of the last run, if it has run and exited.
    public var lastExitStatus: Int?

    /// Creates a status.
    ///
    /// - Parameters:
    ///   - pid: Process ID while running.
    ///   - lastExitStatus: Exit status of the last run.
    public init(pid: Int? = nil, lastExitStatus: Int? = nil) {
        self.pid = pid
        self.lastExitStatus = lastExitStatus
    }

    /// Whether the job has a running process.
    public var isRunning: Bool { pid != nil }
}

/// A scheduled or background job found on this Mac.
public struct Job: Identifiable, Hashable, Sendable {
    /// Launchd label, or a synthetic label for cron lines.
    public var label: String
    /// Where the job is defined.
    public var source: JobSource
    /// Plist path, or `nil` for cron.
    public var path: String?
    /// Command line the job runs.
    public var command: [String]
    /// Every reason the job starts.
    public var triggers: [Trigger]
    /// Whether the plist sets `Disabled` or an override disables it.
    public var isDisabled: Bool
    /// Live state, when the job is loaded and visible to this user.
    public var status: JobStatus?
    /// Session types from `LimitLoadToSessionType`; `nil` when the plist doesn't limit them.
    public var sessionTypes: [String]?
    /// Whether launchd has the job loaded; `nil` when unknown (cron jobs, or launchctl gave no data).
    public var isLoaded: Bool?
    /// Log file paths from `StandardOutPath` and `StandardErrorPath`.
    public var logPaths: [String]
    /// What starts the job as its definition writes it: the crontab line, or launchd's start keys
    /// such as "StartCalendarInterval · Minute = 15; RunAtLoad = true".
    public var triggerSource: String?
    /// Where the job comes from: an app's name, a project folder's or "crontab"; `nil` when none is known.
    public var origin: String?

    /// Creates a job.
    ///
    /// - Parameters:
    ///   - label: Launchd label, or a synthetic label for cron lines.
    ///   - source: Where the job is defined.
    ///   - path: Plist path, if any.
    ///   - command: Command line.
    ///   - triggers: Reasons the job starts.
    ///   - isDisabled: Whether the job is disabled.
    ///   - status: Live state, if loaded.
    ///   - isLoaded: Whether launchd has it loaded, if known.
    ///   - sessionTypes: Session types it is limited to, if any.
    ///   - logPaths: Output log paths.
    ///   - triggerSource: What starts the job, as its definition writes it.
    ///   - origin: Where the job comes from, if known.
    public init(
        label: String,
        source: JobSource,
        path: String? = nil,
        command: [String] = [],
        triggers: [Trigger] = [],
        isDisabled: Bool = false,
        status: JobStatus? = nil,
        isLoaded: Bool? = nil,
        sessionTypes: [String]? = nil,
        logPaths: [String] = [],
        triggerSource: String? = nil,
        origin: String? = nil
    ) {
        self.label = label
        self.source = source
        self.path = path
        self.command = command
        self.triggers = triggers
        self.isDisabled = isDisabled
        self.status = status
        self.isLoaded = isLoaded
        self.sessionTypes = sessionTypes
        self.logPaths = logPaths
        self.triggerSource = triggerSource
        self.origin = origin
    }

    /// Whether the job won't run as defined: disabled, or known not to be loaded.
    public var isOff: Bool { isDisabled || isLoaded == false }

    /// Unique per definition: two plists may declare the same label.
    public var id: String { "\(source.rawValue):\(path ?? label)" }

    /// Calendar schedules among the triggers.
    public var calendarSchedules: [CalendarSchedule] {
        triggers.compactMap { if case .calendar(let schedule) = $0 { schedule } else { nil } }
    }

    /// Shortest `StartInterval` among the triggers, in seconds.
    public var intervalSeconds: Int? {
        triggers.compactMap { if case .interval(let seconds) = $0 { seconds } else { nil } }.min()
    }

    /// Whether the job runs on a clock, by calendar or interval.
    public var isTimed: Bool { !calendarSchedules.isEmpty || intervalSeconds != nil }

    /// Next calendar firing strictly after `date`, across all calendar triggers.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - calendar: Calendar and time zone to evaluate in.
    /// - Returns: The earliest next firing, or `nil` if the job has no calendar trigger or never fires.
    public func nextFire(after date: Date, in calendar: Calendar) -> Date? {
        calendarSchedules.compactMap { $0.nextFire(after: date, in: calendar) }.min()
    }

    /// Whether the job's `StartInterval` runs it before its next calendar time, so that time would overstate
    /// the wait. launchd doesn't expose where the interval is in its cycle, so a whole interval is compared.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - calendar: Calendar and time zone to evaluate in.
    /// - Returns: `true` for an interval job with no calendar time, or one sooner than its next calendar time.
    public func intervalComesFirst(after date: Date, in calendar: Calendar) -> Bool {
        guard let seconds = intervalSeconds else { return false }
        guard let next = nextFire(after: date, in: calendar) else { return true }
        return date.addingTimeInterval(TimeInterval(seconds)) < next
    }
}
