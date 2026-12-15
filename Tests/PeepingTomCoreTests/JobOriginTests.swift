import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct JobOriginTests {
    /// A home folder with repositories: one inside another, one whose `.git` is a file, one named like an app, a
    /// tool's in a hidden folder, and some where projects aren't looked for.
    private func fixtureHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(path: "peeping-tom-home-\(UUID().uuidString)")
        for folder in [
            "code/photo-archive", "code/photo-archive/vendor/resizer", "code/site.app", ".nvm", "Documents/taxes",
            "Library/plugin", "Notes",
        ] {
            let git = folder == "Notes" ? "" : "/.git"
            try FileManager.default.createDirectory(
                at: home.appending(path: folder + git), withIntermediateDirectories: true)
        }
        let worktree = home.appending(path: "code/worktree")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        try Data("gitdir: elsewhere".utf8).write(to: worktree.appending(path: ".git"))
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
            (["\(home.path)/code/worktree/run.sh"], "worktree"),
            (["\(home.path)/code/site.app/build.sh"], "site.app"),
            (["\(home.path)/Documents/taxes/run.sh"], nil),
            (["\(home.path)/Library/plugin/run.sh"], nil),
            (
                [
                    "/Applications/Xcode.app/Contents/Developer/usr/bin/python3",
                    "\(home.path)/code/photo-archive/backup.py",
                ], "photo-archive"
            ),
            (["\(home.path)/code/photo-archive/node_modules/Electron.app/Contents/MacOS/Electron"], "photo-archive"),
            (["/usr/local/bin/run", "--config=\(home.path)/code/photo-archive/run.toml"], "photo-archive"),
            (["/bin/sh", "-c", "cd '\(home.path)/code/photo-archive' && ./run.sh"], "photo-archive"),
            (["/bin/zsh", "-lc", "~/code/photo-archive/run.sh >> /tmp/run.log 2>&1"], "photo-archive"),
            (["/bin/zsh", "-lc", "/usr/bin/open -a Foo.app"], nil),
            ([], nil),
        ]
        for (command, expected) in cases {
            #expect(JobOrigin.name(for: command, home: home) == expected, "\(command)")
        }
    }

    @Test func workingDirectoryCountsAfterTheCommand() throws {
        let home = try fixtureHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let project = "\(home.path)/code/photo-archive"
        #expect(JobOrigin.name(for: ["run", "report"], workingDirectory: project, home: home) == "photo-archive")
        let updater = ["/Applications/Example.app/Contents/MacOS/updater"]
        #expect(JobOrigin.name(for: updater, workingDirectory: project, home: home) == "Example")
    }

    @Test func guardedFoldersCoverThemselvesAndWhatTheyHold() {
        let home = URL(filePath: "/Users/you")
        #expect(GuardedFolders.contain("/Users/you/Documents", home: home))
        #expect(GuardedFolders.contain("/Users/you/Library/Mobile Documents/notes.txt", home: home))
        #expect(!GuardedFolders.contain("/Users/you/Documents-old/run.sh", home: home))
        #expect(!GuardedFolders.contain("/Users/you/Library/Logs/run.log", home: home))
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
