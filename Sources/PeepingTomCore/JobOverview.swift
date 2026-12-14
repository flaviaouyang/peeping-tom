import Foundation

/// The band at the top of a job's details: when it runs, and what state it is in.
///
/// A job that won't run, disabled or not loaded, shows its configured schedule and never a next run.
public struct JobOverview: Hashable, Sendable {
    /// A caption, a large value, and a line under it.
    public struct Figure: Hashable, Sendable {
        /// The caption, such as "Next run".
        public var caption: String
        /// The value, such as "09:15".
        public var value: String
        /// The line under the value, such as "In 23 min".
        public var detail: String
    }

    /// The next run, or the configured schedule of a job that won't run.
    public var schedule: Figure
    /// Running (noting a disabled job's state), off, not loaded, scheduled (cron, which keeps no state) or idle.
    public var status: Figure
    /// Whether the status's detail reports a failed last run.
    public var showsFailure: Bool
    /// How the last finished run ended, such as "Last run OK" or "Last run exit 1".
    public var lastRun: String
    /// The run after the next; `nil` for a job that won't run, for one on an interval, whose runs can't be placed
    /// in time, and for one with fewer than two runs ahead.
    public var followingRun: Date?

    /// Describes a job at a moment.
    ///
    /// - Parameters:
    ///   - job: The job.
    ///   - now: The current moment.
    ///   - calendar: Supplies the time zone.
    ///   - clock: How times read; 24-hour unless given.
    public init(job: Job, now: Date, calendar: Calendar, clock: ClockStyle = .twentyFourHour) {
        lastRun = Self.lastRun(job)
        schedule =
            job.isOff ? Self.configured(job, clock: clock) : Self.next(job, now: now, calendar: calendar, clock: clock)
        showsFailure = false
        // A job disabled while running still runs now; it just won't start again.
        if job.status?.isRunning == true {
            status = Figure(caption: "Status", value: "Running", detail: job.isDisabled ? "Disabled in launchd" : "")
        } else if job.isDisabled {
            status = Figure(caption: "Status", value: "Off", detail: "Disabled in launchd")
        } else if job.isLoaded == false {
            status = Figure(caption: "Status", value: "Not loaded", detail: "Won\u{2019}t run")
        } else if job.source == .cron {
            status = Figure(caption: "Status", value: "Scheduled", detail: "Cron keeps no run state")
        } else {
            status = Figure(caption: "Status", value: "Idle", detail: lastRun)
            showsFailure = job.lastRunFailed
        }
        let fires = job.isOff || job.intervalSeconds != nil ? [] : job.nextFires(after: now, count: 2, in: calendar)
        followingRun = fires.count == 2 ? fires[1] : nil
    }

    /// The next run: an interval when it comes before any calendar time, else the next calendar time.
    private static func next(_ job: Job, now: Date, calendar: Calendar, clock: ClockStyle) -> Figure {
        if job.intervalComesFirst(after: now, in: calendar), let seconds = job.intervalSeconds {
            return Figure(caption: "Next run", value: TimeText.interval(seconds), detail: "Counted from when it loaded")
        }
        if let date = job.nextFire(after: now, in: calendar) {
            let relative = TimeText.relativeExact(date, now: now)
            return Figure(
                caption: "Next run",
                value: TimeText.clock(date, now: now, calendar: calendar, style: clock, withTime: true),
                detail: relative.prefix(1).uppercased() + relative.dropFirst())
        }
        if let seconds = job.intervalSeconds {
            return Figure(caption: "Next run", value: TimeText.interval(seconds), detail: "Counted from when it loaded")
        }
        return Figure(caption: "Next run", value: "Not timed", detail: untimed(job, clock: clock))
    }

    /// The schedule as configured, without a time it will run: the most frequent of the calendar schedules and
    /// the interval, counting the rest as "and N more", else what starts it.
    private static func configured(_ job: Job, clock: ClockStyle) -> Figure {
        let schedules = job.describedCalendarSchedules.filter { $0.period != nil }
        let others = schedules.count + (job.intervalSeconds == nil ? 0 : 1) - 1
        func more(_ detail: String) -> String { others > 0 ? "\(detail), and \(others) more" : detail }
        let first = schedules.min { $0.period! < $1.period! }
        if let seconds = job.intervalSeconds, seconds < first?.period?.seconds ?? .max {
            return Figure(
                caption: "Schedule", value: "Every \(TimeText.interval(seconds))",
                detail: more("Counted from when it loads"))
        }
        if let first, let frequency = first.frequency {
            return Figure(caption: "Schedule", value: frequency, detail: more(first.timing(clock)))
        }
        return Figure(caption: "Schedule", value: "Not timed", detail: untimed(job, clock: clock))
    }

    private static func untimed(_ job: Job, clock: ClockStyle) -> String {
        job.triggers.first?.summary(clock) ?? "Never started on its own"
    }

    /// What the last finished run left. A running job that never exited is on its first run since loading.
    private static func lastRun(_ job: Job) -> String {
        switch job.status?.lastExitStatus {
        case nil where job.status?.isRunning == true: "First run since it loaded"
        case nil: "Hasn't run yet"
        case 0: "Last run OK"
        case let code?: "Last run exit \(code)"
        }
    }
}
