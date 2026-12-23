import Foundation
import Testing

@testable import PeepingTomCore

@Suite final class SubprocessTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func aCommandGivesItsLinesAndHowItEnded() async throws {
        #expect(try await Subprocess("/bin/echo", ["one\ntwo"], timeout: 20).run() == .init(lines: ["one", "two"]))
        #expect(try await Subprocess("/usr/bin/false", [], timeout: 20).run().end == .failed)
        #expect(try await Subprocess("/bin/sleep", ["30"], timeout: 0.2).run().end == .timedOut)
        await #expect(throws: (any Error).self) {
            try await Subprocess("/com.example/missing", [], timeout: 20).run()
        }
    }

    @Test func aFailedCommandKeepsWhatItPrinted() async throws {
        let arguments = ["-e", "print qq(out\\n); print STDERR qq(why\\n); exit 1"]
        let kept = try await Subprocess("/usr/bin/perl", arguments, keepsErrors: true, timeout: 20).run()
        #expect(kept == .init(lines: ["out"], errors: ["why"], end: .failed))
        #expect(try await Subprocess("/usr/bin/perl", arguments, timeout: 20).run().errors.isEmpty)
    }

    @Test(arguments: ["STDOUT", "STDERR"])
    func aCommandThatPrintsTooMuchIsStopped(stream: String) async throws {
        let script = "$SIG{PIPE} = 'IGNORE'; print \(stream) 'x' x 65536 while 1"
        let output = try await Subprocess("/usr/bin/perl", ["-e", script], keepsErrors: true, timeout: 60).run()
        #expect(output == .init(lines: [], end: .tooLong))
        // As much as fits is kept.
        let most = "print \(stream) 'x' x \(Subprocess.maxOutput)"
        let kept = try await Subprocess("/usr/bin/perl", ["-e", most], keepsErrors: true, timeout: 60).run()
        #expect(kept.end == .finished)
        #expect((kept.lines + kept.errors).map(\.utf8.count) == [Subprocess.maxOutput])
    }

    @Test(arguments: ["", "\\n"])
    func aServerWithAnEndlessLineIsStopped(end: String) async throws {
        let script = "print 'x' x \(Subprocess.maxLine + 1), qq(\(end)); sleep 60"
        #expect(try await server(script, timeout: 60).run() == .init(lines: [], end: .tooLong))
    }

    @Test func aConversationSendsTheRestOnceItIsOpenAndEndsWhenAnswered() async throws {
        let output = try await server("while (<STDIN>) { print $_ =~ s/method/result/r }").run()
        #expect(output.end == .finished)
        #expect(output.lines == [#"{"id":0,"result":"open"}"#, #"{"id":1,"result":"ask"}"#])
    }

    @Test func aServerThatStaysAfterItsInputEndsIsStopped() async throws {
        let script = "$SIG{TERM} = 'IGNORE'; while (<STDIN>) { print $_ =~ s/method/result/r } sleep 60"
        let started = ContinuousClock.now
        #expect(try await server(script).run().end == .finished)
        #expect(ContinuousClock.now - started < .seconds(20))
    }

    @Test func aServerThatLeavesOrStaysSilentEndsTheConversation() async throws {
        #expect(try await server("close STDIN; exit 1").run().end == .failed)
        #expect(try await server("sleep 60", timeout: 0.5).run().end == .timedOut)
    }

    /// A stand-in for a JSON-RPC server.
    private func server(_ script: String, timeout: TimeInterval = 20) -> Subprocess {
        Subprocess(
            "/usr/bin/perl", ["-e", "$| = 1; \(script)"],
            conversation: RPCConversation(
                opening: #"{"id":0,"method":"open"}"#, followUps: [#"{"id":1,"method":"ask"}"#], awaited: [1]),
            timeout: timeout)
    }

    @Test(arguments: ["DEFAULT", "IGNORE"])
    func aCommandThatHangsAfterClosingItsOutputIsEnded(onTerminate: String) async throws {
        let command = try hangingCommand(onTerminate: onTerminate, timeout: 2)
        let started = ContinuousClock.now
        #expect(try await command.run().end == .timedOut)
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

    @Test(arguments: [false, true], ["DEFAULT", "IGNORE"])
    func whatTheCommandStartedEndsWithIt(parentExits: Bool, onTerminate: String) async throws {
        let command = try commandWithChild(parentExits: parentExits, onTerminate: onTerminate, timeout: 60)
        let running = Task { try await command.run() }
        try await wait { self.family.count == 2 }
        let family = family
        try #require(family.count == 2)
        // The exited parent stays uncollected while its child holds the output open.
        if parentExits { try await wait { Self.hasExited(family[0]) } }
        #expect(kill(family[1], 0) == 0)
        running.cancel()
        await #expect(throws: CancellationError.self) { try await running.value }
        for process in family { try await wait { kill(process, 0) == -1 && errno == ESRCH } }
    }

    @Test func aTimeoutEndsWhatTheCommandStarted() async throws {
        let command = try commandWithChild(parentExits: true, onTerminate: "DEFAULT", timeout: 2)
        #expect(try await command.run().end == .timedOut)
        try #require(family.count == 2)
        for process in family { try await wait { kill(process, 0) == -1 && errno == ESRCH } }
    }

    /// The process numbers of a command and of the child it started, once both run.
    private var family: [pid_t] {
        ((try? String(contentsOf: pidFile, encoding: .utf8)) ?? "").split(separator: " ").compactMap { pid_t($0) }
    }

    /// A command that starts a long-lived child, which holds its output open, and then exits or hangs.
    private func commandWithChild(
        parentExits: Bool, onTerminate: String, timeout: TimeInterval
    ) throws -> Subprocess {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = """
            $SIG{TERM} = $ARGV[1]; my $child = fork; if (!$child) { sleep 60; exit }
            open my $file, '>', "$ARGV[0].new"; print $file "$$ $child"; close $file; rename "$ARGV[0].new", $ARGV[0];
            sleep 60 unless $ARGV[2];
            """
        return Subprocess(
            "/usr/bin/perl", ["-e", script, pidFile.path, onTerminate, parentExits ? "1" : "0"], timeout: timeout)
    }

    /// Whether a child of this process has exited, without collecting it.
    private static func hasExited(_ process: pid_t) -> Bool {
        var info = siginfo_t()
        return waitid(P_PID, id_t(process), &info, WEXITED | WNOHANG | WNOWAIT) == 0 && info.si_pid == process
    }

    private var pidFile: URL { folder.appending(path: "pid") }
    /// The hanging command's process, once it has closed its output.
    private var child: pid_t? { (try? String(contentsOf: pidFile, encoding: .utf8)).flatMap { pid_t($0) } }

    /// A command that closes its output, leaves its process number in a file and then hangs.
    private func hangingCommand(onTerminate: String, timeout: TimeInterval) throws -> Subprocess {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = """
            $SIG{TERM} = $ARGV[1]; close STDOUT;
            open my $file, '>', "$ARGV[0].new"; print $file $$; close $file; rename "$ARGV[0].new", $ARGV[0];
            sleep 60;
            """
        return Subprocess("/usr/bin/perl", ["-e", script, pidFile.path, onTerminate], timeout: timeout)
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
