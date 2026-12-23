import Foundation
import Testing

@testable import PeepingTomCore

private let noon = DockerCauses.date("2026-12-16T12:00:00Z")!
private let mark = "[com.docker.backend.updater] copy /Applications/Docker.app (4.101.0) to <HOME>/x"
private let virtualMachine = "com.apple.Virtualization.Virtua"

private func docker(_ replies: [String: [String]]) -> DockerCauses {
    DockerCauses(logDirectory: URL(filePath: "/nonexistent")) { replies[$0[1]] ?? [] }
}

private func image(_ tagged: String, _ name: String) -> String {
    #"{"Metadata":{"LastTagTime":"\#(tagged)"},"RepoTags":["\#(name)"],"Size":2000000000}"#
}

private let replies = [
    "ls": ["a", "b", "a"],
    "inspect": [
        image("2026-12-16T11:30:00.1Z", "com.example/app:latest"),
        image("2026-12-12T11:30:00.1Z", "com.example/old:latest"),
        "not JSON", #"{"Size":5}"#,
    ],
    "du": [
        #"{"CreatedAt":"2026-12-16 11:29:00.1 +0000 UTC","Size":"1.5GB"}"#,
        #"{"CreatedAt":"2026-12-12 11:29:00.1 +0000 UTC","Size":"8.192kB"}"#,
        #"{"CreatedAt":"2026-12-16 11:29:00.1 +0000 UTC","Size":"8 potatoes"}"#,
        #"{"CreatedAt":"soon"}"#,
    ],
]

@Suite final class DiskCauseTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func updatesAreCountedAcrossRotatedLogs() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let logs = [
            "com.docker.backend.log":
                "[2026-12-16T11:50:00.6Z]\(mark)\n[2026-12-16T11:51:00.1Z][x] no\npartial \(mark)\n",
            "com.docker.backend.log.20261216-101623.607":
                "[2026-12-16T09:00:00.1Z]\(mark)\n[2026-12-16T11:40:00.6Z]\(mark)\n",
            "other.log": "[2026-12-16T11:50:00.6Z]\(mark)\n",
        ]
        for (name, text) in logs {
            let file = folder.appending(path: name)
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: noon], ofItemAtPath: file.path)
        }
        let causes = DockerCauses(logDirectory: folder) { _ in [] }
        let cause = try await causes.cause(of: "com.docker.backend", since: noon - 3_600)
        #expect(cause?.size == 9_400_000_000)
        #expect(cause?.reason.contains("2 times") == true)
        #expect(try await causes.cause(of: "com.docker.backend", since: noon + 1) == nil)
    }

    @Test func imagesAndCacheAddedInTheWindowAreCounted() async throws {
        let cause = try await docker(replies).cause(of: virtualMachine, since: noon - 3_600)
        #expect(cause == DiskCause(reason: "Docker pulled or built com.example/app:latest", size: 5_250_000_000))
        #expect(try await docker(replies).cause(of: virtualMachine, since: noon) == nil)
        var withoutImages = replies
        withoutImages["ls"] = []
        #expect(
            try await docker(withoutImages).cause(of: virtualMachine, since: noon - 3_600)
                == DiskCause(reason: "Docker ran a build", size: 2_250_000_000))
    }

    @Test func otherProgramsAreNotLookedUp() async throws {
        let causes = DockerCauses(logDirectory: folder) { _ in throw DockerError.failed }
        #expect(try await causes.cause(of: "editor", since: noon) == nil)
        await #expect(throws: DockerError.failed) { try await causes.cause(of: virtualMachine, since: noon) }
        await #expect(throws: (any Error).self) { try await causes.cause(of: "com.docker.backend", since: noon) }
    }

    @Test func aCommandGivesItsLinesOrSaysWhyNot() async throws {
        #expect(try await DockerCommand("/bin/echo", ["one\ntwo"], timeout: 20).run() == ["one", "two"])
        await #expect(throws: DockerError.failed) { try await DockerCommand("/usr/bin/false", [], timeout: 20).run() }
        await #expect(throws: DockerError.timedOut) {
            try await DockerCommand("/bin/sleep", ["30"], timeout: 0.2).run()
        }
        await #expect(throws: (any Error).self) {
            try await DockerCommand("/com.example/missing", [], timeout: 20).run()
        }
    }

    @Test(arguments: ["DEFAULT", "IGNORE"])
    func aCommandThatHangsAfterClosingItsOutputIsEnded(onTerminate: String) async throws {
        let command = try hangingCommand(onTerminate: onTerminate, timeout: 2)
        let started = ContinuousClock.now
        await #expect(throws: DockerError.timedOut) { try await command.run() }
        #expect(ContinuousClock.now - started < .seconds(20))
        try await expectGone()
    }

    @Test func cancellingTheTaskEndsTheCommand() async throws {
        let command = try hangingCommand(onTerminate: "DEFAULT", timeout: 60)
        let running = Task { try await command.run() }
        try await wait { self.child != nil }
        running.cancel()
        await #expect(throws: CancellationError.self) { try await running.value }
        try await expectGone()
    }

    @Test func aCancelledTaskStartsNoCommand() async throws {
        let command = try hangingCommand(onTerminate: "DEFAULT", timeout: 60)
        let running = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await command.run()
        }
        running.cancel()
        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(child == nil)
    }

    private var pidFile: URL { folder.appending(path: "pid") }
    /// The hanging command's process, once it has closed its output.
    private var child: pid_t? { (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap { pid_t($0) } }

    /// A command that closes its output, leaves its process number in a file and then hangs.
    private func hangingCommand(onTerminate: String, timeout: TimeInterval) throws -> DockerCommand {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = """
            $SIG{TERM} = $ARGV[1]; close STDOUT;
            open my $file, '>', "$ARGV[0].new"; print $file $$; close $file; rename "$ARGV[0].new", $ARGV[0];
            sleep 60;
            """
        return DockerCommand("/usr/bin/perl", ["-e", script, pidFile.path, onTerminate], timeout: timeout)
    }

    /// Expects the hanging command to have ended and been collected: a zombie would still take signals.
    private func expectGone() async throws {
        let child = try #require(child)
        try await wait { kill(child, 0) == -1 && errno == ESRCH }
    }

    private func wait(until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while !isDone(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(isDone())
    }
}
