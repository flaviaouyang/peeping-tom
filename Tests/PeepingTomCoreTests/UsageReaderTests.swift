import Foundation
import Testing

@testable import PeepingTomCore

private let missing = UsageTool(find: { nil }, run: { _, _ in throw CancellationError() })

@Suite struct UsageReaderTests {
    @Test func aMissingToolIsNotInstalled() async throws {
        #expect(try await ClaudeUsageReader(tool: missing).read().state == .notInstalled)
        #expect(try await CodexUsageReader(tool: missing).read().state == .notInstalled)
        #expect(try await AntigravityUsageReader(tool: missing).read().state == .notInstalled)
    }

    @Test func aToolThatCannotStartIsNotAnswering() async throws {
        let broken = tool { _ in throw CocoaError(.fileNoSuchFile) }
        #expect(try await ClaudeUsageReader(tool: broken).read().state == .notAnswering)
        #expect(try await CodexUsageReader(tool: broken).read().state == .notAnswering)
        #expect(try await AntigravityUsageReader(tool: broken).read().state == .notAnswering)
    }

    @Test func cancellingIsNoReading() async {
        let cancelled = tool { _ in throw CancellationError() }
        await #expect(throws: CancellationError.self) { try await ClaudeUsageReader(tool: cancelled).read() }
        await #expect(throws: CancellationError.self) { try await CodexUsageReader(tool: cancelled).read() }
        await #expect(throws: CancellationError.self) { try await AntigravityUsageReader(tool: cancelled).read() }
    }
}
