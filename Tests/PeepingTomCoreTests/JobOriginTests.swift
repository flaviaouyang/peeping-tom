import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct JobOriginTests {
    /// A home folder with two repositories, one inside the other, and a tool cloned into a hidden folder.
    private func fixtureHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "peeping-tom-home-\(UUID().uuidString)")
        for folder in ["code/photo-archive", "code/photo-archive/vendor/resizer", ".nvm", "Notes"] {
            let git = folder == "Notes" ? "" : "/.git"
            try FileManager.default.createDirectory(
                at: home.appending(path: folder + git), withIntermediateDirectories: true)
        }
        return home
    }

    @Test func namesTheAppOrTheProject() throws {
        let home = try fixtureHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let cases: [(command: [String], expected: String?)] = [
            (["/Applications/Example.app/Contents/MacOS/updater"], "Example"),
            (["/Applications/Outer.app/Contents/Library/Inner.app/Contents/MacOS/Inner"], "Outer"),
            (["/usr/bin/python3", "-I", "\(home.path)/code/photo-archive/scripts/backup.py"], "photo-archive"),
            (["/usr/local/bin/run", "--project", "\(home.path)/code/photo-archive"], "photo-archive"),
            (["\(home.path)/code/photo-archive/.venv/bin/python", "-m", "backup"], "photo-archive"),
            (["\(home.path)/code/photo-archive/vendor/resizer/run"], "resizer"),
            (["\(home.path)/.nvm/bin/node", "\(home.path)/code/photo-archive/index.js"], "photo-archive"),
            (["\(home.path)/.nvm/bin/node"], nil),
            (["\(home.path)/Notes/sync.sh"], nil),
            (["\(home.path)-other/code/run"], nil),
            (["/usr/local/bin/postgres", "-D", "/usr/local/var/db"], nil),
            ([], nil),
        ]
        for (command, expected) in cases {
            #expect(JobOrigin.name(for: command, home: home) == expected, "\(command)")
        }
    }

    @Test func homeFolderItselfIsNotAProject() throws {
        let home = try fixtureHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appending(path: ".git"), withIntermediateDirectories: true)
        #expect(JobOrigin.name(for: ["\(home.path)/Notes/sync.sh"], home: home) == nil)
    }

    @Test func rowDetailPutsTheDueTimeFirst() {
        let schedule = CalendarSchedule(minutes: [0], hours: [9])
        var job = Job(label: "com.example.report", source: .userAgent, triggers: [.calendar(schedule)])
        #expect(job.rowDetail(due: "tomorrow") == "tomorrow")
        #expect(job.rowDetail() == "every day at 09:00")
        #expect(job.rowDetail(clock: .twelveHour) == "every day at 9:00AM")
        job.origin = "photo-archive"
        #expect(job.rowDetail(due: "tomorrow") == "tomorrow · from photo-archive")
        #expect(job.rowDetail() == "from photo-archive")
    }
}
