import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct JobOverviewTests {
    private let now = date(2026, 12, 12, 8, 52)
    private let hourly = CalendarSchedule(minutes: [15])

    private func job(
        _ triggers: [Trigger], disabled: Bool = false, loaded: Bool? = true, status: JobStatus? = nil,
        source: JobSource = .userAgent
    ) -> Job {
        Job(
            label: "com.example.sync-notes", source: source, triggers: triggers, isDisabled: disabled, status: status,
            isLoaded: loaded)
    }

    private func overview(_ job: Job) -> JobOverview { JobOverview(job: job, now: now, calendar: toronto) }

    @Test func aJobThatRunsGivesItsNextAndFollowingRun() {
        let result = overview(job([.calendar(hourly), .atLoad], status: JobStatus(lastExitStatus: 0)))
        #expect(result.schedule == .init(caption: "Next run", value: "09:15", detail: "In 23 min"))
        #expect(result.status == .init(caption: "Status", value: "Idle", detail: "Last run OK"))
        #expect(result.followingRun == date(2026, 12, 12, 10, 15))
        #expect(!result.showsFailure)
    }

    @Test func aRunOnAnotherDayShowsItsDay() {
        let result = overview(job([.calendar(CalendarSchedule(minutes: [30], hours: [8], days: [14]))]))
        #expect(result.schedule == .init(caption: "Next run", value: "Mon 08:30", detail: "In 2 days"))
        #expect(result.followingRun == date(2027, 1, 14, 8, 30))
    }

    @Test func aFailedRunKeepsIdleAndShowsTheExitCode() {
        let result = overview(job([.calendar(hourly)], status: JobStatus(lastExitStatus: 1)))
        #expect(result.status == .init(caption: "Status", value: "Idle", detail: "Last run exit 1"))
        #expect(result.showsFailure)
    }

    @Test func aDisabledJobShowsItsScheduleWithoutANextRun() {
        let result = overview(job([.calendar(hourly), .atLoad], disabled: true, status: JobStatus(lastExitStatus: 1)))
        #expect(result.schedule == .init(caption: "Schedule", value: "Hourly", detail: "At :15"))
        #expect(result.status == .init(caption: "Status", value: "Off", detail: "Disabled in launchd"))
        #expect(result.followingRun == nil)
        #expect(!result.showsFailure)
    }

    @Test func aJobDisabledWhileRunningStillRuns() {
        let result = overview(job([.calendar(hourly)], disabled: true, status: JobStatus(pid: 4182)))
        #expect(result.status == .init(caption: "Status", value: "Running", detail: "Disabled in launchd"))
        #expect(result.schedule.caption == "Schedule")
    }

    @Test func aJobNotLoadedWontRun() {
        let result = overview(job([.calendar(hourly)], loaded: false))
        #expect(result.schedule == .init(caption: "Schedule", value: "Hourly", detail: "At :15"))
        #expect(result.status == .init(caption: "Status", value: "Not loaded", detail: "Won\u{2019}t run"))
        #expect(result.followingRun == nil)
    }

    @Test func anOffJobsScheduleNamesItsPeriod() {
        let cases: [([Trigger], String, String)] = [
            ([.calendar(CalendarSchedule(minutes: [0, 30]))], "Hourly", "At :00 and :30"),
            ([.calendar(CalendarSchedule(minutes: [0], hours: [9, 21]))], "Daily", "At 09:00 and 21:00"),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: Array(9...17)))], "Daily",
                "Every day, hourly from 09:00 to 17:00"
            ),
            ([.calendar(CalendarSchedule(minutes: [30], hours: [8], weekdays: [1]))], "Weekly", "Mondays at 08:30"),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [9], weekdays: Array(0...6)))], "Daily",
                "At 09:00"
            ),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [3], days: [1]))], "Monthly",
                "On day 1 of the month at 03:00"
            ),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [0], days: [1], months: [1]))], "Yearly",
                "On day 1 of the month in January at 00:00"
            ),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [3], days: [1], weekdays: [1]))], "Weekly",
                "On day 1 of the month or Mondays at 03:00"
            ),
            ([.calendar(CalendarSchedule())], "Every minute", "All day, every day"),
            ([.calendar(CalendarSchedule(months: [6]))], "Every minute", "Every minute, in June"),
            ([.calendar(CalendarSchedule(minutes: [15], months: [6]))], "Hourly", "Every hour at :15, in June"),
            ([.calendar(CalendarSchedule(hours: [9]))], "Every minute", "Every day, every minute of hour 09"),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [9], weekdays: [1])), .calendar(hourly)], "Hourly",
                "At :15, and 1 more"
            ),
            ([.interval(seconds: 600), .atLoad], "Every 10 min", "Counted from when it loads"),
            (
                [.calendar(CalendarSchedule(minutes: [0], hours: [9])), .interval(seconds: 600)], "Every 10 min",
                "Counted from when it loads, and 1 more"
            ),
            ([.calendar(hourly), .interval(seconds: 86_400)], "Hourly", "At :15, and 1 more"),
            ([.keepAlive], "Not timed", "Kept running"),
            ([.calendar(CalendarSchedule(hours: [25]))], "Not timed", "Never (a value is out of range)"),
            ([], "Not timed", "Never started on its own"),
        ]
        for (triggers, value, detail) in cases {
            let result = overview(job(triggers, disabled: true))
            #expect(result.schedule == .init(caption: "Schedule", value: value, detail: detail))
        }
    }

    @Test func intervalsAndCronKeepTheirWording() {
        let polling = overview(job([.interval(seconds: 600)]))
        #expect(polling.schedule == .init(caption: "Next run", value: "10 min", detail: "Counted from when it loaded"))
        #expect(polling.followingRun == nil)
        let cron = overview(job([.calendar(hourly)], loaded: nil, source: .cron))
        #expect(cron.status == .init(caption: "Status", value: "Scheduled", detail: "Cron keeps no run state"))
        let running = overview(job([.keepAlive], status: JobStatus(pid: 812)))
        #expect(running.schedule == .init(caption: "Next run", value: "Not timed", detail: "Kept running"))
        #expect(running.status.value == "Running")
        #expect(running.lastRun == "First run since it loaded")
    }
}
