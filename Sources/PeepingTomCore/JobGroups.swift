import Foundation

/// A job with its next calendar firing.
public struct UpcomingJob: Hashable, Sendable, Identifiable {
    /// The job.
    public var job: Job
    /// Its next firing.
    public var date: Date

    public var id: String { job.id }
}

/// Jobs sorted into the groups the popover shows, each job in exactly one group.
public struct JobGroups: Sendable {
    /// Calendar jobs firing within the horizon, soonest first.
    public var nextUp: [UpcomingJob] = []
    /// Calendar jobs whose next firing is beyond the horizon, soonest first.
    public var later: [UpcomingJob] = []
    /// Jobs on a `StartInterval` and no calendar, shortest interval first.
    public var interval: [Job] = []
    /// Jobs kept running.
    public var alwaysOn: [Job] = []
    /// Jobs that only run when loaded, at login or boot.
    public var atLoad: [Job] = []
    /// Jobs started by paths, mounts or on demand.
    public var onEvents: [Job] = []
    /// Disabled jobs.
    public var disabled: [Job] = []

    /// Sorts jobs into groups.
    ///
    /// A job with a calendar trigger goes by its next firing even if it also has other
    /// triggers; otherwise the first of interval, kept running and at load decides.
    ///
    /// - Parameters:
    ///   - jobs: Jobs to sort.
    ///   - now: The current moment.
    ///   - horizon: How far ahead counts as next up.
    ///   - calendar: Supplies the time zone.
    public init(jobs: [Job], now: Date, horizon: TimeInterval = 86_400, calendar: Calendar) {
        let end = now.addingTimeInterval(horizon)
        for job in jobs {
            if job.isDisabled {
                disabled.append(job)
            } else if !job.calendarSchedules.isEmpty {
                guard let date = job.nextFire(after: now, in: calendar) else {
                    onEvents.append(job)
                    continue
                }
                let upcoming = UpcomingJob(job: job, date: date)
                if date < end {
                    nextUp.append(upcoming)
                } else {
                    later.append(upcoming)
                }
            } else if job.intervalSeconds != nil {
                interval.append(job)
            } else if job.triggers.contains(.keepAlive) {
                alwaysOn.append(job)
            } else if job.triggers.contains(.atLoad) {
                atLoad.append(job)
            } else {
                onEvents.append(job)
            }
        }
        nextUp.sort { ($0.date, $0.job.label) < ($1.date, $1.job.label) }
        later.sort { ($0.date, $0.job.label) < ($1.date, $1.job.label) }
        interval.sort { ($0.intervalSeconds ?? 0, $0.label) < ($1.intervalSeconds ?? 0, $1.label) }
    }

    /// Number of jobs across all groups.
    public var count: Int {
        nextUp.count + later.count + interval.count + alwaysOn.count + atLoad.count + onEvents.count + disabled.count
    }
}

extension Job {
    /// Short human name: the label's last dotted part with dashes and underscores as
    /// spaces ("com.example.backup-nightly" gives "Backup nightly"); for cron, the program's
    /// file name.
    public var displayName: String {
        let base: Substring
        if source == .cron {
            let commandLine = command.last ?? label
            let program = commandLine.split(separator: " ").first ?? Substring(label)
            base = program.split(separator: "/").last ?? program
        } else {
            base = label.split(separator: ".").last ?? Substring(label)
        }
        let words = base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The next calendar firings after `date`, across all calendar triggers.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - count: How many firings to return at most.
    ///   - calendar: Supplies the time zone.
    /// - Returns: Up to `count` firings, earliest first.
    public func nextFires(after date: Date, count: Int, in calendar: Calendar) -> [Date] {
        var found: [Date] = []
        var cursor = date
        while found.count < count, let next = nextFire(after: cursor, in: calendar) {
            found.append(next)
            cursor = next
        }
        return found
    }

    /// Whether the job's last run exited with a non-zero status.
    public var lastRunFailed: Bool {
        guard let status = status?.lastExitStatus else { return false }
        return status != 0
    }
}
