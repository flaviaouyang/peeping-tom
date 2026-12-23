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

    @Test func updatesAreCountedAcrossRotatedLogs() throws {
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
        let cause = try causes.cause(of: "com.docker.backend", since: noon - 3_600)
        #expect(cause?.size == 9_400_000_000)
        #expect(cause?.reason.contains("2 times") == true)
        #expect(try causes.cause(of: "com.docker.backend", since: noon + 1) == nil)
    }

    @Test func imagesAndCacheAddedInTheWindowAreCounted() throws {
        let cause = try docker(replies).cause(of: virtualMachine, since: noon - 3_600)
        #expect(cause == DiskCause(reason: "Docker pulled or built com.example/app:latest", size: 5_250_000_000))
        #expect(try docker(replies).cause(of: virtualMachine, since: noon) == nil)
        var withoutImages = replies
        withoutImages["ls"] = []
        #expect(
            try docker(withoutImages).cause(of: virtualMachine, since: noon - 3_600)
                == DiskCause(reason: "Docker ran a build", size: 2_250_000_000))
    }

    @Test func otherProgramsAreNotLookedUp() throws {
        let causes = DockerCauses(logDirectory: folder) { _ in throw DockerError.failed }
        #expect(try causes.cause(of: "editor", since: noon) == nil)
        #expect(throws: DockerError.failed) { try causes.cause(of: virtualMachine, since: noon) }
        #expect(throws: (any Error).self) { try causes.cause(of: "com.docker.backend", since: noon) }
    }

    @Test func aCommandGivesItsLinesOrSaysWhyNot() throws {
        #expect(try DockerCauses.run("/bin/echo", ["one\ntwo"], timeout: 20) == ["one", "two"])
        #expect(throws: DockerError.failed) { try DockerCauses.run("/usr/bin/false", [], timeout: 20) }
        #expect(throws: DockerError.timedOut) { try DockerCauses.run("/bin/sleep", ["30"], timeout: 0.2) }
    }
}
