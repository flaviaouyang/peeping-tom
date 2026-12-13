import Foundation

/// One calendar firing of a job.
public struct Firing: Hashable, Sendable, Identifiable {
    /// The job that fires.
    public var job: Job
    /// When it fires.
    public var date: Date

    public var id: String { "\(job.id)@\(date.timeIntervalSinceReferenceDate)" }
}

/// Lays jobs out in time.
public enum Timeline {
    /// Every calendar firing of `jobs` inside `interval`, earliest first.
    ///
    /// Interval jobs are left out: launchd counts their period from when the job was
    /// loaded, which it does not report, so their clock times are unknown.
    ///
    /// - Parameters:
    ///   - jobs: Jobs to lay out; disabled jobs are skipped.
    ///   - interval: The window.
    ///   - calendar: Calendar and time zone to evaluate in.
    ///   - perJobLimit: Most firings per schedule, so every-minute jobs stay cheap.
    /// - Returns: Firings sorted by date, then label.
    public static func firings(
        of jobs: [Job],
        in interval: DateInterval,
        calendar: Calendar,
        perJobLimit: Int = 1_440
    ) -> [Firing] {
        jobs.filter { !$0.isDisabled }
            .flatMap { job in
                Set(job.calendarSchedules.flatMap { $0.fires(in: interval, calendar: calendar, limit: perJobLimit) })
                    .map { Firing(job: job, date: $0) }
            }
            .sorted { ($0.date, $0.job.label) < ($1.date, $1.job.label) }
    }
}
