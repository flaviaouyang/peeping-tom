import Foundation
import Testing

@testable import PeepingTomCore

/// The calls a reader made.
actor Calls {
    private(set) var all: [UsageTool.Call] = []
    func add(_ call: UsageTool.Call) { all.append(call) }
}

/// A stand-in for a vendor's tool, which starts nothing.
func tool(
    calls: Calls = Calls(), _ answer: @escaping @Sendable (UsageTool.Call) throws -> Subprocess.Output
) -> UsageTool {
    UsageTool(
        find: { "/com.example/tool" },
        run: { _, call in
            await calls.add(call)
            return try answer(call)
        })
}

func date(_ text: String) -> Date { JSON.date(text)! }

@Suite struct UsageToolTests {
    @Test(arguments: [
        ("You are not logged into Antigravity.", UsageState.signedOut),
        ("Not logged in · Please run /login", .signedOut),
        ("codex account authentication required to read rate limits", .signedOut),
        ("error: unknown option '--json'", .outOfDate),
        ("Invalid request: unknown variant `account/rateLimits/read`", .outOfDate),
        ("could not resolve host", .notAnswering),
        ("", .notAnswering),
    ])
    func aFailureIsReadFromItsWords(text: String, state: UsageState) {
        #expect(UsageTool.failure(text) == state)
    }

    @Test func aRunWithoutAnAnswerIsJudgedByHowItEnded() {
        #expect(UsageTool.failure(nil) == .notAnswering)
        #expect(UsageTool.failure(.init(lines: ["hello"])) == .outOfDate)
        #expect(UsageTool.failure(.init(lines: ["hello"], end: .failed)) == .notAnswering)
        #expect(UsageTool.failure(.init(lines: [], end: .timedOut)) == .notAnswering)
        #expect(UsageTool.failure(.init(lines: [], end: .tooLong)) == .outOfDate)
        #expect(UsageTool.failure(.init(lines: [], errors: ["not signed in"], end: .failed)) == .signedOut)
    }

    @Test func onlyAnExecutableFileIsFound() {
        #expect(UsageTool.firstExecutable(in: ["/com.example/x", "/usr/bin", "/etc/hosts", "/bin/ls"]) == "/bin/ls")
        #expect(UsageTool.firstExecutable(in: ["/com.example/x"]) == nil)
        #expect(UsageTool.environment(for: "/com.example/bin/x")["PATH"]?.hasPrefix("/com.example/bin:/opt") == true)
    }

    @Test func plansAreWrittenAsNames() {
        #expect(UsageTool.planName("max") == "Max")
        #expect(UsageTool.planName("edu_plus") == "Edu Plus")
        #expect(UsageTool.planName("unknown") == nil)
        #expect(UsageTool.planName("") == nil)
        #expect(UsageTool.planName(nil) == nil)
    }

    @Test func timesAreReadWithAndWithoutFractions() {
        let noon = Date(timeIntervalSince1970: 1_797_422_400)
        #expect(JSON.date("2026-12-16T12:00:00Z") == noon)
        #expect(JSON.date("2026-12-16T12:00:00.123456+00:00") == noon)
        #expect(JSON.date("2026-12-16T14:00:00+02:00") == noon)
        #expect(JSON.date("soon") == nil)
        #expect(JSON.date(nil) == nil)
    }
}
