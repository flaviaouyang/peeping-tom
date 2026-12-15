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
            (["/Applications/Xcodes.app/Contents/MacOS/Xcodes"], "Xcodes"),
            (["/Applications/Xcode-16.4.app/Contents/Developer/usr/bin/python3"], nil),
            (["\(home.path)/documents/taxes/run.sh"], nil),
            (["/bin/sh", "-c", "cd $HOME/code/photo-archive && ./run.sh"], "photo-archive"),
            (["/usr/bin/env", "bash", "-c", "set -e\ncd ~/code/photo-archive\n./run.sh"], "photo-archive"),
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

    @Test func linksAreFollowedButNeverIntoGuardedFolders() throws {
        let home = try fixtureHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let links = ["papers": "Documents", "work": "\(home.path)/code", "chain": "papers/taxes", "loop": "loop"]
        for (name, target) in links {
            try FileManager.default.createSymbolicLink(
                atPath: home.appending(path: name).path, withDestinationPath: target)
        }
        #expect(JobOrigin.name(for: ["\(home.path)/work/photo-archive/run.sh"], home: home) == "photo-archive")
        for path in ["papers/taxes/run.sh", "chain/run.sh", "loop/run.sh"] {
            #expect(JobOrigin.name(for: ["\(home.path)/\(path)"], home: home) == nil, "\(path)")
        }
    }

    @Test func aLinkedGitFolderCountsWithoutBeingFollowed() throws {
        let home = try fixtureHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let project = home.appending(path: "code/linked")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        // The target doesn't exist, so a check that followed the link would find nothing.
        try FileManager.default.createSymbolicLink(
            atPath: project.appending(path: ".git").path, withDestinationPath: "../../Documents/missing.git")
        #expect(JobOrigin.name(for: ["\(project.path)/run.sh"], home: home) == "linked")
    }

    /// Walks paths over invented links, recording every path read, none of which may be in a guarded folder.
    @Test func guardedFoldersAreNeverTouched() {
        let links = [
            "/Users/you/papers": "Documents", "/Users/you/code/rel": "../../you/Documents/taxes",
            "/Users/you/chain": "papers/taxes", "/Users/you/loop": "loop", "/Users/you/work": "code/photos",
            "/opt/logs": "/Users/you/Documents", "/Users/you/out": "/opt/logs", "/var": "private/var",
        ]
        let cases: [(path: String, expected: GuardedFolders.Destination)] = [
            ("/Users/you/Documents", .guarded), ("/Users/you/documents/run.sh", .guarded),
            ("/Users/you/Library/Mobile Documents/notes.txt", .guarded), ("/Users/you/papers/run.sh", .guarded),
            ("/Users/you/code/rel/run.sh", .guarded), ("/Users/you/code/../papers/run.sh", .guarded),
            ("/Users/you/chain/run.sh", .guarded), ("/opt/logs/run.log", .guarded),
            ("/Users/you/out/run.log", .guarded), ("/Users/you/loop/run.sh", .endless),
            ("/Users/you/Documents-old/run.sh", .path("/Users/you/Documents-old/run.sh")),
            ("/Users/you/work/../run.sh", .path("/Users/you/code/run.sh")),
            ("/var/log/./run.log", .path("/private/var/log/run.log")), ("/..", .path("/")),
        ]
        for (path, expected) in cases {
            var read: [String] = []
            let destination = GuardedFolders.follow(path, home: URL(filePath: "/Users/you")) {
                read.append($0)
                return links[$0]
            }
            #expect(destination == expected, "\(path)")
            #expect(!read.contains { $0.lowercased().hasPrefix("/users/you/documents/") }, "\(path)")
            #expect(!read.contains("/Users/you/Documents"), "\(path)")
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
