import Foundation
import Testing
@testable import PeepingTomCore

@Suite struct CrontabTests {
    @Test func parsesScheduleLinesAndSkipsTheRest() {
        let text = """
            # nightly backup
            SHELL=/bin/sh

            15 3 * * * /usr/local/bin/backup --quiet
            @reboot /usr/local/bin/warm-cache
            not a cron line
            """
        let jobs = Crontab.jobs(from: text)
        #expect(jobs.map(\.label) == ["crontab line 4", "crontab line 5"])
        #expect(jobs[0].command == ["/bin/sh", "-c", "/usr/local/bin/backup --quiet"])
        #expect(jobs[0].triggers == [.calendar(CalendarSchedule(minutes: [15], hours: [3]))])
        #expect(jobs[1].triggers == [.atLoad])
        #expect(
            jobs.map(\.triggerSource) == [
                "15 3 * * * /usr/local/bin/backup --quiet", "@reboot /usr/local/bin/warm-cache",
            ])
    }

    @Test func expandsListsRangesStepsAndNames() {
        let parsed = Crontab.parse(line: "*/15 9-17/4 1,15 jan-mar mon-fri cmd")
        #expect(
            parsed?.trigger
                == .calendar(
                    CalendarSchedule(
                        minutes: [0, 15, 30, 45], hours: [9, 13, 17], days: [1, 15], weekdays: [1, 2, 3, 4, 5],
                        months: [1, 2, 3]
                    )))
    }

    @Test func singleValueWithStepRunsToTheEnd() {
        #expect(Crontab.parse(line: "50/5 * * * * cmd")?.trigger == .calendar(CalendarSchedule(minutes: [50, 55])))
    }

    @Test func starStepInDayFieldRequiresBothDayAndWeekday() {
        guard case .calendar(let schedule) = Crontab.parse(line: "0 0 */2 * 1 cmd")?.trigger else {
            Issue.record("expected a calendar trigger")
            return
        }
        #expect(schedule.requiresDayAndWeekday)
        #expect(
            Crontab.parse(line: "0 0 1 * 1 cmd")?.trigger
                == .calendar(CalendarSchedule(minutes: [0], hours: [0], days: [1], weekdays: [1])))
    }

    @Test func shortcutsExpand() {
        #expect(
            Crontab.parse(line: "@weekly cmd")?.trigger
                == .calendar(CalendarSchedule(minutes: [0], hours: [0], weekdays: [0])))
        #expect(Crontab.parse(line: "@hourly cmd")?.trigger == .calendar(CalendarSchedule(minutes: [0])))
    }

    @Test(arguments: [
        "61 * * * * cmd", "* * * * *", "5-1 * * * * cmd", "*/0 * * * * cmd", "@sometimes cmd", "1-2-3 * * * * cmd",
        "+5 * * * * cmd", "@daily",
    ])
    func rejectsMalformedLines(line: String) {
        #expect(Crontab.parse(line: line) == nil)
    }
}

@Suite struct LaunchdPlistTests {
    @Test func readsCommandTriggersAndLogs() {
        let plist: [String: Any] = [
            "Label": "com.example.report",
            "ProgramArguments": ["/usr/local/bin/report", "--daily"],
            "StartCalendarInterval": ["Hour": 9, "Minute": 0],
            "StartInterval": 600,
            "RunAtLoad": true,
            "StandardOutPath": "/tmp/report.log",
            "StandardErrorPath": "/tmp/report.log",
        ]
        let job = LaunchdPlist.job(from: plist, path: "/x/com.example.report.plist", source: .userAgent)
        #expect(job.label == "com.example.report")
        #expect(job.command == ["/usr/local/bin/report", "--daily"])
        #expect(
            job.triggers == [.calendar(CalendarSchedule(minutes: [0], hours: [9])), .interval(seconds: 600), .atLoad])
        #expect(job.logPaths == ["/tmp/report.log"])
        #expect(job.logTitles == ["Log"])
        #expect(job.intervalSeconds == 600)
        #expect(job.isTimed)
    }

    @Test func separateLogsAreTitledByStream() {
        func job(_ logs: [String: String]) -> Job {
            LaunchdPlist.job(
                from: logs.merging(["Label": "com.example.logs"]) { $1 }, path: "/x/a.plist", source: .userAgent)
        }
        let both = job(["StandardOutPath": "/tmp/example.out", "StandardErrorPath": "/tmp/example.err"])
        #expect(both.logPaths == ["/tmp/example.out", "/tmp/example.err"])
        #expect(both.logTitles == ["Output log", "Error log"])
        #expect(job(["StandardErrorPath": "/tmp/example.err"]).logTitles == ["Log"])
        #expect(job([:]).logTitles.isEmpty)
    }

    @Test func calendarArrayGivesOneScheduleEach() {
        let plist: [String: Any] = ["Label": "a", "StartCalendarInterval": [["Weekday": 1, "Hour": 8], ["Day": 1]]]
        let job = LaunchdPlist.job(from: plist, path: "/x/a.plist", source: .userAgent)
        #expect(job.calendarSchedules == [CalendarSchedule(hours: [8], weekdays: [1]), CalendarSchedule(days: [1])])
    }

    @Test func badEntryInCalendarArrayKeepsTheRest() {
        let plist: [String: Any] = ["Label": "a", "StartCalendarInterval": [["Hour": 3], "bogus"] as [Any]]
        let job = LaunchdPlist.job(from: plist, path: "/x/a.plist", source: .userAgent)
        #expect(job.calendarSchedules == [CalendarSchedule(hours: [3])])
    }

    @Test func programOverridesFirstArgument() {
        let plist: [String: Any] = ["Label": "a", "Program": "/bin/real", "ProgramArguments": ["argv0", "--flag"]]
        #expect(
            LaunchdPlist.job(from: plist, path: "/x/a.plist", source: .userAgent).command == ["/bin/real", "--flag"])
    }

    @Test func keepAliveDictionaryAndEventsAndFallbackLabel() {
        let plist: [String: Any] = [
            "KeepAlive": ["SuccessfulExit": false],
            "WatchPaths": ["/etc/hosts"],
            "MachServices": ["com.example.service": true],
            "Disabled": true,
        ]
        let job = LaunchdPlist.job(from: plist, path: "/x/com.example.watch.plist", source: .globalDaemon)
        #expect(job.label == "com.example.watch")
        #expect(job.triggers == [.keepAlive, .watchPaths(["/etc/hosts"]), .onDemand])
        #expect(job.isDisabled)
    }

    @Test func noTriggersMeansOnDemandAndKeepAliveFalseIsIgnored() {
        let job = LaunchdPlist.job(from: ["Label": "a", "KeepAlive": false], path: "/x/a.plist", source: .userAgent)
        #expect(job.triggers == [.onDemand])
    }
}

@Suite struct LaunchctlTests {
    @Test func parsesList() {
        let text =
            "PID\tStatus\tLabel\n-\t0\tcom.example.idle\n4321\t0\tcom.example.busy\n-\t-9\tcom.example.killed\nbad line\n"
        let statuses = Launchctl.list(text)
        #expect(statuses["com.example.idle"] == JobStatus(pid: nil, lastExitStatus: 0))
        #expect(statuses["com.example.busy"]?.isRunning == true)
        #expect(statuses["com.example.killed"]?.lastExitStatus == -9)
        #expect(statuses.count == 3)
    }

    @Test func parsesPrintServicesBlockOnly() {
        let text = """
            system = {
            \tservices = {
            \t\t       0      - \tcom.example.idle
            \t\t    1608      - \tcom.example.busy
            \t\t       0      1 \tcom.example.failed
            \t\t       0   (pe) \tcom.example.odd
            \t}
            \tother = {
            \t\t       5      0 \tcom.example.elsewhere
            \t}
            }
            """
        let statuses = Launchctl.printServices(text)
        #expect(statuses["com.example.idle"] == JobStatus())
        #expect(statuses["com.example.busy"] == JobStatus(pid: 1608))
        #expect(statuses["com.example.failed"] == JobStatus(lastExitStatus: 1))
        #expect(statuses["com.example.odd"] == JobStatus())
        #expect(statuses["com.example.elsewhere"] == nil)
    }

    @Test func parsesDisabledOverrides() {
        let text = """
            \tdisabled services = {
            \t\t"com.example.off" => disabled
            \t\t"com.example.on" => enabled
            \t\t"com.example.odd" => maybe
            \t}
            """
        #expect(Launchctl.disabledOverrides(text) == ["com.example.off": true, "com.example.on": false])
    }
}

@Suite struct TriggerSourceTests {
    /// Round-trips through a real plist, as the catalog reads files, so numbers and booleans arrive as NSNumber.
    private func source(_ plist: [String: Any]) throws -> String? {
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let parsed = try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        return LaunchdPlist.job(from: parsed, path: "/tmp/com.example.job.plist", source: .userAgent).triggerSource
    }

    @Test func calendarAndRunAtLoadReadAsWritten() throws {
        let plist: [String: Any] = ["StartCalendarInterval": ["Minute": 15], "RunAtLoad": true]
        #expect(try source(plist) == "StartCalendarInterval · Minute = 15; RunAtLoad = true")
    }

    @Test func eachCalendarEntryIsItsOwnClauseLargestFieldFirst() throws {
        let plist: [String: Any] = [
            "StartCalendarInterval": [["Hour": 2, "Minute": 30], ["Weekday": 1, "Hour": 9, "Minute": 1]]
        ]
        #expect(
            try source(plist)
                == "StartCalendarInterval · Hour = 2, Minute = 30; StartCalendarInterval · Weekday = 1, Hour = 9, Minute = 1"
        )
    }

    @Test func integerOneStaysANumber() throws {
        #expect(try source(["StartInterval": 1]) == "StartInterval = 1")
    }

    @Test func dictionariesAndListsAreSpelledOut() throws {
        let plist: [String: Any] = [
            "KeepAlive": ["SuccessfulExit": false, "PathState": ["/tmp/flag": true]],
            "WatchPaths": ["/tmp/a", "/tmp/b"],
            "MachServices": ["com.example.service": true],
        ]
        #expect(
            try source(plist)
                == "KeepAlive · PathState = {/tmp/flag = true}, SuccessfulExit = false; WatchPaths = /tmp/a, /tmp/b; "
                + "MachServices · com.example.service = true")
    }

    @Test func noStartKeysMeansNoSource() throws {
        #expect(try source(["Label": "com.example.job", "ProgramArguments": ["/bin/true"]]) == nil)
    }
}
