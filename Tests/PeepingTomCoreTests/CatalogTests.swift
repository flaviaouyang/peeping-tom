import Foundation
import Testing
@testable import PeepingTomCore

@Suite struct JobCatalogTests {
    private func fixtureDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "peeping-tom-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let plists: [String: [String: Any]] = [
            "com.example.daily.plist": [
                "Label": "com.example.daily", "StartCalendarInterval": ["Hour": 9, "Minute": 0],
                "Program": "/Applications/Example.app/Contents/MacOS/daily",
            ],
            "com.example.off.plist": ["Label": "com.example.off", "RunAtLoad": true],
            "com.example.window.plist": [
                "Label": "com.example.window", "RunAtLoad": true, "LimitLoadToSessionType": "LoginWindow",
            ],
        ]
        for (name, plist) in plists {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: directory.appending(path: name))
        }
        try Data("not a plist".utf8).write(to: directory.appending(path: "broken.plist"))
        try Data("ignored".utf8).write(to: directory.appending(path: "notes.txt"))
        return directory
    }

    @Test func joinsPlistsWithStatusOverridesAndCron() throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let outputs: [String: String] = [
            "list": "PID\tStatus\tLabel\n77\t0\tcom.example.daily\n",
            "print-disabled gui/501": "disabled services = {\n\t\"com.example.off\" => disabled\n}\n",
            "-l": "0 * * * * /usr/bin/true\n",
        ]
        let catalog = JobCatalog(
            userID: 501,
            directory: { $0 == .userAgent ? directory : nil },
            runner: { _, arguments in outputs[arguments.joined(separator: " ")] }
        )
        let jobs = catalog.load(sources: [.cron, .userAgent, .systemDaemon])
        #expect(jobs.map(\.label) == ["com.example.daily", "com.example.off", "com.example.window", "crontab line 1"])
        #expect(jobs[0].status == JobStatus(pid: 77, lastExitStatus: 0))
        #expect(jobs[1].isDisabled)
        #expect(jobs.map(\.isLoaded) == [true, false, nil, nil])
        #expect(jobs[2].sessionTypes == ["LoginWindow"])
        #expect(jobs[3].source == .cron)
        #expect(jobs.map(\.origin) == ["Example", nil, nil, "crontab"])
    }

    @Test func rechecksOneJobInItsOwnDomain() {
        let outputs: [String: String] = [
            "list": "PID\tStatus\tLabel\n-\t0\tcom.example.agent\n",
            "print system": "services = {\n\t 812\t 0\tcom.example.daemon\n}\n",
        ]
        let catalog = JobCatalog(userID: 501, runner: { _, arguments in outputs[arguments.joined(separator: " ")] })
        #expect(
            catalog.currentStatus(of: Job(label: "com.example.agent", source: .userAgent))
                == JobStatus(lastExitStatus: 0))
        #expect(
            catalog.currentStatus(of: Job(label: "com.example.daemon", source: .globalDaemon))
                == JobStatus(pid: 812, lastExitStatus: 0))
        #expect(catalog.currentStatus(of: Job(label: "com.example.gone", source: .userAgent)) == nil)
        #expect(catalog.currentStatus(of: Job(label: "crontab line 1", source: .cron)) == nil)
    }

    @Test func loadStateIsUnknownWhenLaunchctlGivesNothing() throws {
        let directory = try fixtureDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let catalog = JobCatalog(
            userID: 501, directory: { $0 == .userAgent ? directory : nil }, runner: { _, _ in nil })
        #expect(catalog.load(sources: [.userAgent]).allSatisfy { $0.isLoaded == nil && !$0.isOff })
    }

    @Test func timelineSkipsDisabledAndMergesDuplicateFirings() {
        let schedule = CalendarSchedule(minutes: [0], hours: [9])
        let jobs = [
            Job(label: "b", source: .userAgent, triggers: [.calendar(schedule), .calendar(schedule)]),
            Job(label: "a", source: .userAgent, triggers: [.calendar(schedule)]),
            Job(label: "off", source: .userAgent, triggers: [.calendar(schedule)], isDisabled: true),
            Job(label: "interval", source: .userAgent, triggers: [.interval(seconds: 60)]),
        ]
        let window = DateInterval(start: date(2026, 12, 12), end: date(2026, 12, 14))
        let firings = Timeline.firings(of: jobs, in: window, calendar: toronto)
        #expect(firings.map(\.job.label) == ["a", "b", "a", "b"])
        #expect(firings.first?.date == date(2026, 12, 12, 9))
    }

    @Test(arguments: [
        (600, "Every 10 minutes"), (86_400, "Every day"), (3_600, "Every hour"), (90, "Every 90 seconds"),
        (7_200, "Every 2 hours"),
    ])
    func intervalSummary(seconds: Int, expected: String) {
        #expect(Trigger.interval(seconds: seconds).summary() == expected)
    }
}
