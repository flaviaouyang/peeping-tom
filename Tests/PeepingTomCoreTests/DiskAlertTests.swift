import Foundation
import Testing

@testable import PeepingTomCore

private let gigabyte: UInt64 = 1_000_000_000
private let hour: TimeInterval = 3_600

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

/// Gives one cause for every program, or fails.
private struct StubCauses: DiskCauseFinding {
    var size: UInt64?
    var fails = false

    func cause(of program: String, since: Date) throws -> DiskCause? {
        if fails { throw DockerError.failed }
        return size.map { DiskCause(reason: "It updated", size: $0) }
    }
}

/// Finds a cause, but cancels the judgement that asked for it.
private struct CancellingCauses: DiskCauseFinding {
    func cause(of program: String, since: Date) async throws -> DiskCause? {
        withUnsafeCurrentTask { $0?.cancel() }
        return DiskCause(reason: "It updated", size: 9 * gigabyte)
    }
}

/// A history read every five minutes.
private struct Recording {
    var history = DiskHistory()
    private var time: TimeInterval = 0
    private var disk: UInt64 = 0
    private var written: UInt64 = 0

    init() { read(after: 0) }

    var now: Date { at(time) }

    /// Takes a reading after the disk took more and the one program, `indexer`, wrote more.
    mutating func read(after interval: TimeInterval = 300, disk more: UInt64 = 0, program: UInt64 = 0) {
        time += interval
        disk += more
        written += program
        history.add(
            DiskReading(
                bootSession: "boot", counter: DiskCounter(source: .smart, bytes: disk),
                processes: [ProcessWrites(key: "7:1", name: "indexer", bytes: written)]),
            at: now)
    }

    mutating func judge(_ causes: StubCauses = StubCauses()) -> DiskReport {
        var found: [String: DiskCause] = [:]
        found["indexer"] = try? causes.cause(of: "indexer", since: now)
        return history.judge(at: now, causes: found)
    }
}

@Suite struct DiskAlertTests {
    @Test func eachLimitHasItsAlert() {
        var recording = Recording()
        recording.read(disk: 200 * gigabyte, program: 6 * gigabyte)
        #expect(
            recording.judge().alerts == [
                DiskAlert(subject: .program("indexer"), bytes: 6 * gigabyte, since: at(0)),
                DiskAlert(subject: .diskHour, bytes: 200 * gigabyte),
                DiskAlert(subject: .diskDay, bytes: 200 * gigabyte),
            ])
        #expect(
            recording.history.ledger?.alerted.keys.sorted() == ["device:day", "device:hour", "process:indexer"])
    }

    @Test func anAlertIsGivenOnceADay() {
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        #expect(recording.judge().alerts.count == 1)
        recording.read(program: 6 * gigabyte)
        #expect(recording.judge().alerts.isEmpty)
        recording.read(after: 24 * hour)
        recording.read(program: 6 * gigabyte)
        #expect(recording.judge().alerts.count == 1)
    }

    @Test func aFirstReadingAndAGapGiveNoAlerts() {
        var recording = Recording()
        #expect(recording.judge().alerts.isEmpty)
        recording.read(after: 1_000, disk: 300 * gigabyte, program: 60 * gigabyte)
        let report = recording.judge()
        #expect(report.alerts.isEmpty)
        #expect(report.summary.needsAttention)
        recording.read()
        #expect(recording.judge().alerts.map(\.subject) == [.diskHour, .diskDay])
    }

    @Test func aFullCauseHasItsOwnKeyAndCannotHideALaterAlert() {
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        let report = recording.judge(StubCauses(size: 9 * gigabyte))
        #expect(report.alerts.map(\.isExplained) == [true])
        #expect(report.summary.spike?.cause?.reason == "It updated")
        #expect(recording.history.ledger?.alerted.keys.sorted() == ["process:indexer:explained"])
        #expect(recording.history.ledger?.explained["indexer"]?.bytes == 6 * gigabyte)
        recording.read(program: 24 * gigabyte)
        let later = recording.judge(StubCauses(size: 9 * gigabyte))
        #expect(later.alerts.map(\.isExplained) == [false])
        #expect(later.alerts.first?.cause?.size == 9 * gigabyte)
    }

    @Test func aPartialCauseKeepsThePlainKey() {
        var recording = Recording()
        recording.read(program: 30 * gigabyte)
        let report = recording.judge(StubCauses(size: 9 * gigabyte))
        #expect(report.alerts.map(\.isExplained) == [false])
        #expect(report.summary.spike?.cause?.size == 9 * gigabyte)
        #expect(recording.history.ledger?.alerted.keys.sorted() == ["process:indexer"])
        #expect(recording.history.ledger?.explained.isEmpty == true)
    }

    @Test func causesAreLookedUpForProgramsThatAreDueAnAlert() async {
        var recording = Recording()
        recording.read(program: 4 * gigabyte)
        let causes = StubCauses(size: 9 * gigabyte)
        #expect(await recording.history.causes(at: recording.now, from: causes).isEmpty)
        recording.read(program: 2 * gigabyte)
        #expect(await recording.history.causes(at: recording.now, from: causes).keys.sorted() == ["indexer"])
        recording.read(after: 1_000)
        #expect(await recording.history.causes(at: recording.now, from: causes).isEmpty)
    }

    @Test func aFailedLookupLeavesTheAlertUnchanged() async {
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        #expect(await recording.history.causes(at: recording.now, from: StubCauses(fails: true)).isEmpty)
        #expect(
            recording.judge(StubCauses(fails: true)).alerts == [
                DiskAlert(subject: .program("indexer"), bytes: 6 * gigabyte, since: at(0))
            ])
    }

    @Test func explainedWritesStayQuietWhileTheyAreInTheHour() {
        var recording = Recording()
        recording.read(program: 7 * gigabyte)
        _ = recording.judge(StubCauses(size: 9 * gigabyte))
        recording.read()
        let same = recording.judge(StubCauses(fails: true))
        #expect(same.alerts.isEmpty)
        #expect(same.summary.spike?.cause?.reason == "It updated")
        recording.read(program: gigabyte)
        #expect(recording.judge().alerts.map(\.bytes) == [8 * gigabyte])
    }

    @Test func anExplanationLastsAnHour() {
        var recording = Recording()
        recording.read(program: 7 * gigabyte)
        _ = recording.judge(StubCauses(size: 9 * gigabyte))
        for _ in 1...13 { recording.read() }
        recording.read(program: 7 * gigabyte)
        #expect(recording.judge().alerts.count == 1)
    }

    @Test func theLedgerIsSavedAndAFileWithoutOneStillLoads() throws {
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        let without = try JSONEncoder().encode(recording.history)
        #expect(try JSONDecoder().decode(DiskHistory.self, from: without) == recording.history)
        #expect(!String(decoding: without, as: UTF8.self).contains("ledger"))
        _ = recording.judge(StubCauses(size: 9 * gigabyte))
        let with = try JSONEncoder().encode(recording.history)
        #expect(try JSONDecoder().decode(DiskHistory.self, from: with) == recording.history)
    }

    @Test func theRecorderJudgesAndRemembers() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DiskHistoryStore(directory: folder)
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        try store.save(recording.history)
        let now = recording.now
        let recorder = DiskRecorder(store: store, causes: StubCauses(), now: { now })
        #expect(try await recorder.judge().alerts.count == 1)
        let relaunched = DiskRecorder(store: store, causes: StubCauses(), now: { now })
        #expect(try await relaunched.judge().alerts.isEmpty)
    }

    @Test func aCancelledJudgementRecordsAndSavesNothing() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DiskHistoryStore(directory: folder)
        var recording = Recording()
        recording.read(program: 6 * gigabyte)
        try store.save(recording.history)
        let now = recording.now
        let recorder = DiskRecorder(store: store, causes: CancellingCauses(), now: { now })
        let judging = Task { try await recorder.judge() }
        await #expect(throws: CancellationError.self) { try await judging.value }
        #expect(await recorder.history == recording.history)
        #expect(store.load() == recording.history)
        let later = DiskRecorder(store: store, causes: StubCauses(), now: { now })
        #expect(try await later.judge().alerts.count == 1)
    }
}
