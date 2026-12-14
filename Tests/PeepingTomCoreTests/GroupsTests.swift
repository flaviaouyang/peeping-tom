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
            Job(
                label: "com.example.never-but-polls", source: .userAgent,
                triggers: [.calendar(CalendarSchedule(hours: [25])), .interval(seconds: 7_200)]
            ),
            Job(label: "com.example.off", source: .userAgent, triggers: [.calendar(daily)], isDisabled: true),
        ]
        let groups = JobGroups(jobs: jobs, now: now, calendar: toronto)
        #expect(groups.nextUp.map(\.job.label) == ["com.example.report"])
        #expect(groups.nextUp.first?.date == date(2026, 12, 12, 9))
        #expect(groups.later.map(\.job.label) == ["com.example.new-year"])
        #expect(
            groups.interval.map(\.label) == ["com.example.fetch", "com.example.slow", "com.example.never-but-polls"])
        #expect(groups.alwaysOn.map(\.label) == ["com.example.server"])
        #expect(groups.atLoad.map(\.label) == ["com.example.login"])
        #expect(
            groups.ordered.map(\.label) == [
                "com.example.report", "com.example.new-year", "com.example.fetch", "com.example.slow",
                "com.example.never-but-polls", "com.example.server", "com.example.login", "com.example.watch",
                "com.example.never",
                "com.example.off",
            ])
        #expect(groups.onEvents.map(\.label) == ["com.example.watch", "com.example.never"])
        #expect(groups.disabled.map(\.label) == ["com.example.off"])
        #expect(groups.count == jobs.count)
    }

    @Test(arguments: [
        (Job(label: "com.example.backup-nightly", source: .userAgent), "Backup nightly"),
        (Job(label: "local_sync", source: .userAgent), "Local sync"),
        (Job(label: "com.example.updater.agent", source: .userAgent), "Updater agent"),
        (Job(label: "com.example.sync.2", source: .userAgent), "Sync"),
        (
            Job(label: "cron", source: .cron, command: ["/bin/sh", "-c", "cd /tmp/proj && ./run-report.sh"]),
            "Run report.sh"
        ),
        (Job(label: "cron", source: .cron, command: ["/bin/sh", "-c", "FOO=1 /usr/bin/tidy --all"]), "Tidy"),
        (
            Job(label: "cron", source: .cron, command: ["/bin/sh", "-c", "\"/Applications/My App/x-tool\" -q"]),
            "X tool"
        ),
        (
            Job(label: "crontab line 3", source: .cron, command: ["/bin/sh", "-c", "/usr/local/bin/backup --quiet"]),
            "Backup"
        ),
    ])
    func displayName(job: Job, expected: String) {
        #expect(job.displayName == expected)
    }

    @Test(arguments: [
        ("FOO=\"a b\" /usr/bin/x-run", "x-run"), ("/usr/bin/a || /usr/bin/b", "b"), ("/usr/bin/env X=1 run", "run"),
        ("cd /tmp && ./go.sh", "go.sh"), ("/usr/bin/env -i PATH=/bin run", "run"),
        ("sleep 5 & /usr/bin/backup", "backup"), ("/usr/bin/backup &> /dev/null", "backup"),
        ("/usr/bin/backup &", "backup"), ("/usr/bin/a; /usr/bin/b;", "b"),
        ("/usr/bin/tidy >/dev/null 2>&1", "tidy"), ("echo \"a; b\"", "echo"),
        ("'/Applications/My App/tool' -q", "tool"),
    ])
    func programName(commandLine: String, expected: String) {
        #expect(Job.programName(in: commandLine) == expected)
    }

    @Test func unloadedJobsAreOffNotNextUp() {
        let daily = CalendarSchedule(minutes: [0], hours: [9])
        let jobs = [
            Job(label: "com.example.loaded", source: .userAgent, triggers: [.calendar(daily)], isLoaded: true),
            Job(label: "com.example.gone", source: .userAgent, triggers: [.calendar(daily)], isLoaded: false),
            Job(label: "cron", source: .cron, triggers: [.calendar(daily)]),
        ]
        let groups = JobGroups(jobs: jobs, now: date(2026, 12, 12, 8), calendar: toronto)
        #expect(groups.nextUp.map(\.job.label) == ["com.example.loaded", "cron"])
        #expect(groups.disabled.map(\.label) == ["com.example.gone"])
    }

    @Test func aShortIntervalBeatsALaterCalendarTime() {
        let hourlyAt40 = CalendarSchedule(minutes: [40])
        let dailyAt9 = CalendarSchedule(minutes: [0], hours: [9])
        let jobs = [
            Job(
                label: "com.example.nudge", source: .userAgent,
                triggers: [.calendar(hourlyAt40), .interval(seconds: 600)]),
            Job(
                label: "com.example.weekly-poll", source: .userAgent,
                triggers: [.calendar(dailyAt9), .interval(seconds: 7 * 86_400)]),
        ]
        let now = date(2026, 12, 12, 8)
        let groups = JobGroups(jobs: jobs, now: now, calendar: toronto)
        #expect(groups.interval.map(\.label) == ["com.example.nudge"])
        #expect(groups.nextUp.map(\.job.label) == ["com.example.weekly-poll"])
        #expect(jobs[0].intervalComesFirst(after: now, in: toronto))
        #expect(!jobs[1].intervalComesFirst(after: now, in: toronto))
    }

    @Test func idsStayUniqueWhenTwoPlistsShareALabel() {
        let first = Job(label: "com.example.a", source: .userAgent, path: "/x/a.plist")
        let copy = Job(label: "com.example.a", source: .userAgent, path: "/x/a copy.plist")
        #expect(first.id != copy.id)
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
        #expect(TimeText.clock(date(2028, 2, 29), now: now, calendar: toronto) == "Feb 29, 2028")
        #expect(TimeText.clock(date(2026, 12, 15, 9), now: now, calendar: toronto, withTime: true) == "Tue 09:00")
        #expect(TimeText.clock(date(2027, 3, 1, 6, 30), now: now, calendar: toronto, withTime: true) == "Mar 1, 06:30")
        #expect(TimeText.clock(date(2028, 2, 29), now: now, calendar: toronto, withTime: true) == "Feb 29 2028, 00:00")
    }

    @Test func rowLabelsFitTheTimeColumn() {
        let cases: [(Date, String, String)] = [
            (date(2026, 12, 12, 9), "09:00", "in 8 min"),
            (date(2026, 12, 13, 2, 30), "02:30", "tomorrow"),
            (date(2026, 12, 15, 9), "Tue", "in 3 days"),
            (date(2027, 3, 1, 6, 30), "Mar 1", "in 79 days"),
            (date(2028, 2, 29), "2028", "in 444 days"),
        ]
        for (firing, when, relative) in cases {
            let labels = TimeText.row(firing, now: now, calendar: toronto)
            #expect(labels.when == when && labels.relative == relative)
        }
        let lateNight = date(2026, 12, 12, 23, 50)
        #expect(TimeText.row(date(2026, 12, 13, 0, 20), now: lateNight, calendar: toronto).relative == "in 30 min")
    }

    @Test func exactRelativeKeepsMinutesWithinADay() {
        let cases: [(TimeInterval, String)] = [
            (1_380, "in 23 min"), (4_980, "in 1 h 23 min"), (7_200, "in 2 h"), (93_600, "in 1 day"),
        ]
        for (offset, label) in cases {
            #expect(TimeText.relativeExact(now.addingTimeInterval(offset), now: now) == label)
        }
    }

    @Test func startSummaryJoinsEveryTrigger() {
        let job = Job(
            label: "com.example.sync", source: .userAgent,
            triggers: [.calendar(CalendarSchedule(minutes: [15])), .atLoad, .keepAlive])
        #expect(job.startSummary() == "Every hour at :15, when loaded and kept running")
        #expect(Job(label: "com.example.idle", source: .userAgent).startSummary() == "Never started on its own")
        let weekly = Job(
            label: "com.example.weekly", source: .userAgent,
            triggers: [
                .interval(seconds: 3_600), .calendar(CalendarSchedule(minutes: [30], hours: [8], weekdays: [1])),
            ])
        #expect(weekly.startSummary() == "Every hour and Mondays at 08:30")
    }

    @Test func midSentenceKeepsDayAndMonthNamesCapitalised() {
        #expect("Every hour at :15".midSentence == "every hour at :15")
        #expect("When loaded (at login or boot)".midSentence == "when loaded (at login or boot)")
        #expect("Mondays at 08:30".midSentence == "Mondays at 08:30")
        #expect("Sunday".midSentence == "Sunday")
        #expect("March 1 at 09:00".midSentence == "March 1 at 09:00")
        #expect("Mayfly".midSentence == "mayfly")
        #expect("".midSentence == "")
    }

    static let relativeCases: [(TimeInterval, String)] = [
        (0, "now"), (480, "in 8 min"), (5_400, "in 2 h"), (7_140, "in 2 h"), (93_600, "in 1 day"),
        (270_000, "in 3 days"),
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
