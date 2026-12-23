import Foundation
import Testing

@testable import PeepingTomCore

private let gigabyte: UInt64 = 1_000_000_000

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

/// A history built from readings of the running totals.
private struct Recording {
    var history = DiskHistory()
    private var disk: UInt64 = 0
    private var programs: [String: UInt64] = [:]

    /// Takes a reading after the disk and each program wrote more.
    mutating func read(_ seconds: TimeInterval, disk more: UInt64 = 0, _ writes: [String: UInt64] = [:]) {
        disk += more
        programs.merge(writes, uniquingKeysWith: +)
        let processes = programs.map { ProcessWrites(key: $0.key, name: $0.key, bytes: $0.value) }
        history.add(
            DiskReading(bootSession: "boot", counter: DiskCounter(source: .smart, bytes: disk), processes: processes),
            at: at(seconds))
    }

    static func started(_ names: String...) -> Recording {
        var recording = Recording()
        recording.read(0, Dictionary(uniqueKeysWithValues: names.map { ($0, 0) }))
        return recording
    }
}

@Suite struct DiskSummaryTests {
    @Test func aQuietDayNeedsNoAttention() {
        var recording = Recording.started("editor")
        recording.read(300, disk: gigabyte, ["editor": gigabyte])
        let summary = DiskSummary(history: recording.history, now: at(300))
        #expect(!summary.needsAttention)
        #expect(summary.spike == nil)
        #expect(summary.hourBytes == gigabyte)
        #expect(summary.dayBytes == gigabyte)
    }

    @Test(arguments: [(5 * gigabyte - 1, false), (5 * gigabyte, true)])
    func oneProgramNeedsAttentionWhileBothMetersAreQuiet(bytes: UInt64, isOver: Bool) {
        var recording = Recording.started("indexer")
        recording.read(300, disk: bytes, ["indexer": bytes])
        let summary = DiskSummary(history: recording.history, now: at(300))
        #expect(summary.needsAttention == isOver)
        #expect(summary.exceeded == (isOver ? [.programHour] : []))
        #expect(summary.spike == (isOver ? DiskSpike(program: "indexer", bytes: bytes, since: at(0)) : nil))
    }

    @Test(arguments: [(50 * gigabyte - 1, false), (50 * gigabyte, true)])
    func theDiskHasAnHourlyLimit(bytes: UInt64, isOver: Bool) {
        var recording = Recording.started()
        recording.read(300, disk: bytes)
        let summary = DiskSummary(history: recording.history, now: at(300))
        #expect(summary.exceeded == (isOver ? [.diskHour] : []))
        #expect(summary.spike == (isOver ? DiskSpike(bytes: bytes) : nil))
    }

    @Test(arguments: [(200 * gigabyte - 1, false), (200 * gigabyte, true)])
    func theDiskHasADailyLimit(bytes: UInt64, isOver: Bool) {
        var recording = Recording.started()
        recording.read(600, disk: bytes)
        recording.read(8_000)
        let summary = DiskSummary(history: recording.history, now: at(8_000))
        #expect(summary.exceeded == (isOver ? [.diskDay] : []))
        #expect(summary.hourBytes == 0)
    }

    @Test func writesOlderThanAnHourLeaveAProgramsWindow() {
        var recording = Recording.started("indexer")
        recording.read(300, ["indexer": 4 * gigabyte])
        for step in 2...13 { recording.read(Double(step) * 300) }
        recording.read(14 * 300, ["indexer": 2 * gigabyte])
        let summary = DiskSummary(history: recording.history, now: at(14 * 300))
        #expect(summary.offenders.isEmpty)
        #expect(summary.topWriters.first?.hourBytes == 2 * gigabyte)
        #expect(summary.topWriters.first?.dayBytes == 6 * gigabyte)
    }

    @Test func programWritesFromBeforeAGapStayOutOfTheLastHour() {
        var recording = Recording.started("indexer")
        recording.read(300, ["indexer": 4 * gigabyte])
        // More than 15 minutes later.
        recording.read(1_500, ["indexer": 9 * gigabyte])
        recording.read(1_800, ["indexer": 2 * gigabyte])
        let summary = DiskSummary(history: recording.history, now: at(1_800))
        #expect(!summary.needsAttention)
        #expect(summary.topWriters.first?.hourBytes == 2 * gigabyte)
        #expect(summary.topWriters.first?.dayBytes == 6 * gigabyte)
    }

    @Test func aSpikeStartsWhereTheLeadingProgramBeganToWriteMuch() {
        var recording = Recording.started("indexer", "sync")
        recording.read(300, ["indexer": 2_000_000])
        recording.read(600, ["indexer": 8 * gigabyte, "sync": 6 * gigabyte])
        recording.read(900, ["indexer": gigabyte])
        let summary = DiskSummary(history: recording.history, now: at(900))
        #expect(summary.offenders.map(\.name) == ["indexer", "sync"])
        #expect(summary.spike == DiskSpike(program: "indexer", bytes: 9_002_000_000, since: at(300)))
    }

    @Test func theTopWritersOverTheirLimitAreTheOffenders() {
        var recording = Recording.started("editor", "indexer", "sync")
        recording.read(300, ["editor": gigabyte])
        recording.read(600, ["indexer": 8 * gigabyte, "sync": 6 * gigabyte])
        let summary = DiskSummary(history: recording.history, now: at(600))
        #expect(summary.topWriters.map(\.name) == ["indexer", "sync", "editor"])
        #expect(summary.topWriters.filter(summary.offenders.contains) == summary.offenders)
        #expect(summary.offenders.map(\.since) == [at(300), at(300)])
        #expect(summary.topWriters.last?.since == nil)
    }

    @Test func theDayIsSplitIntoHoursEndingNow() {
        var recording = Recording.started()
        recording.read(600, disk: 3)
        recording.read(86_400 - 3_600, disk: 0)
        recording.read(86_400 - 3_300, disk: 0)
        recording.read(86_400 - 3_000, disk: 7)
        let summary = DiskSummary(history: recording.history, now: at(86_400))
        #expect(summary.hours.count == 24)
        #expect(summary.hours.first == DiskHour(start: at(0), bytes: 3))
        #expect(summary.hours.last == DiskHour(start: at(86_400 - 3_600), bytes: 7))
        #expect(summary.busiestHour == summary.hours.last)
        #expect(summary.dayBytes == 10)
        #expect(summary.hourBytes == 7)
    }

    @Test func anEmptyHistoryHasEmptyHours() {
        let summary = DiskSummary(history: DiskHistory(), now: at(0))
        #expect(summary.hours.count == 24)
        #expect(summary.busiestHour == nil)
        #expect(summary.topWriters.isEmpty)
        #expect(!summary.needsAttention)
    }

    @Test func theTopFiveWritersAreListedWithTheirShares() {
        let names = ["a", "b", "c", "d", "e", "f"]
        var recording = Recording()
        recording.read(0, Dictionary(uniqueKeysWithValues: names.map { ($0, 0) }))
        recording.read(
            300, disk: 100_000_000,
            Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, UInt64($0 + 1) * 1_000_000) }))
        let writers = DiskSummary(history: recording.history, now: at(300)).topWriters
        #expect(writers.map(\.name) == ["f", "e", "d", "c", "b"])
        #expect(writers.first?.share == 0.06)
    }
}
