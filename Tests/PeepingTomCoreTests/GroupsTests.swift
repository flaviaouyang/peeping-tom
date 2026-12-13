import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct JobGroupsTests {
    private let now = date(2026, 12, 12, 8, 52)

    @Test func eachJobLandsInOneGroup() {
        let daily = CalendarSchedule(minutes: [0], hours: [9])
        let yearly = CalendarSchedule(minutes: [0], hours: [0], days: [1], months: [1])
        let jobs = [
            Job(label: "com.example.report", source: .userAgent, triggers: [.calendar(daily), .atLoad]),
            Job(label: "com.example.new-year", source: .userAgent, triggers: [.calendar(yearly)]),
            Job(label: "com.example.fetch", source: .userAgent, triggers: [.interval(seconds: 600), .atLoad]),
            Job(label: "com.example.slow", source: .userAgent, triggers: [.interval(seconds: 3_600)]),
            Job(label: "com.example.server", source: .globalDaemon, triggers: [.atLoad, .keepAlive]),
            Job(label: "com.example.login", source: .userAgent, triggers: [.atLoad]),
            Job(label: "com.example.watch", source: .userAgent, triggers: [.watchPaths(["/tmp/x"])]),
            Job(label: "com.example.never", source: .userAgent, triggers: [.calendar(CalendarSchedule(hours: [25]))]),
            Job(label: "com.example.off", source: .userAgent, triggers: [.calendar(daily)], isDisabled: true),
        ]
        let groups = JobGroups(jobs: jobs, now: now, calendar: toronto)
        #expect(groups.nextUp.map(\.job.label) == ["com.example.report"])
        #expect(groups.nextUp.first?.date == date(2026, 12, 12, 9))
        #expect(groups.later.map(\.job.label) == ["com.example.new-year"])
        #expect(groups.interval.map(\.label) == ["com.example.fetch", "com.example.slow"])
        #expect(groups.alwaysOn.map(\.label) == ["com.example.server"])
        #expect(groups.atLoad.map(\.label) == ["com.example.login"])
        #expect(groups.onEvents.map(\.label) == ["com.example.watch", "com.example.never"])
        #expect(groups.disabled.map(\.label) == ["com.example.off"])
        #expect(groups.count == jobs.count)
    }

    @Test(arguments: [
        (Job(label: "com.example.backup-nightly", source: .userAgent), "Backup nightly"),
        (Job(label: "local_sync", source: .userAgent), "Local sync"),
        (
            Job(label: "crontab line 3", source: .cron, command: ["/bin/sh", "-c", "/usr/local/bin/backup --quiet"]),
            "Backup"
        ),
    ])
    func displayName(job: Job, expected: String) {
        #expect(job.displayName == expected)
    }

    @Test func nextFiresListsAcrossSchedules() {
        let job = Job(
            label: "a", source: .userAgent,
            triggers: [
                .calendar(CalendarSchedule(minutes: [0], hours: [9])),
                .calendar(CalendarSchedule(minutes: [0], hours: [21])),
            ]
        )
        #expect(
            job.nextFires(after: now, count: 3, in: toronto) == [
                date(2026, 12, 12, 9), date(2026, 12, 12, 21), date(2026, 12, 13, 9),
            ]
        )
    }

    @Test func lastRunFailedOnlyForNonZeroExit() {
        #expect(Job(label: "a", source: .userAgent, status: JobStatus(lastExitStatus: 1)).lastRunFailed)
        #expect(!Job(label: "a", source: .userAgent, status: JobStatus(lastExitStatus: 0)).lastRunFailed)
        #expect(!Job(label: "a", source: .userAgent).lastRunFailed)
    }
}

@Suite struct TimeTextTests {
    private let now = date(2026, 12, 12, 8, 52)

    @Test func clockGetsLongerWithDistance() {
        #expect(TimeText.clock(date(2026, 12, 12, 21, 5), now: now, calendar: toronto) == "21:05")
        #expect(TimeText.clock(date(2026, 12, 15, 9), now: now, calendar: toronto) == "Tue 09:00")
        #expect(TimeText.clock(date(2027, 3, 1, 6, 30), now: now, calendar: toronto) == "Mar 1")
    }

    static let relativeCases: [(TimeInterval, String)] = [
        (0, "now"), (480, "in 8 min"), (5_400, "in 1 h"), (93_600, "in 1 day"), (270_000, "in 3 days"),
    ]

    @Test(arguments: relativeCases)
    func relative(offset: TimeInterval, expected: String) {
        #expect(TimeText.relative(now.addingTimeInterval(offset), now: now) == expected)
    }

    @Test(arguments: [(600, "10 min"), (3_600, "1 h"), (86_400, "1 d"), (90, "90 s")])
    func interval(seconds: Int, expected: String) {
        #expect(TimeText.interval(seconds) == expected)
    }
}
