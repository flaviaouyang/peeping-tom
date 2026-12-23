import Foundation
import Testing

@testable import PeepingTomCore

private let megabyte: UInt64 = 1_000_000
private let gigabyte: UInt64 = 1_000_000_000

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

private func process(_ bytes: UInt64, key: String = "7:1", name: String = "writer") -> ProcessWrites {
    ProcessWrites(key: key, name: name, bytes: bytes)
}

private func reading(
    _ bytes: UInt64, _ processes: [ProcessWrites] = [], source: DiskCounter.Source = .smart, boot: String? = "boot-1"
) -> DiskReading {
    DiskReading(bootSession: boot, counter: DiskCounter(source: source, bytes: bytes), processes: processes)
}

private func history(_ readings: (TimeInterval, DiskReading)...) -> DiskHistory {
    var history = DiskHistory()
    for (seconds, reading) in readings { history.add(reading, at: at(seconds)) }
    return history
}

@Suite struct DiskHistoryTests {
    @Test func theFirstReadingIsABaseline() {
        let history = history((1_000, reading(50, [process(10)])))
        #expect(history.samples == [DiskSample(start: nil, end: at(1_000))])
        #expect(history.samples[0].unattributedBytes == nil)
        #expect(history.baseline?.processes == ["7:1": 10])
    }

    @Test func aSampleSplitsVisibleAndUnattributedWrites() throws {
        let sample = try #require(
            history(
                (0, reading(0, [process(0), process(0, key: "8:1", name: "editor")])),
                (300, reading(10 * megabyte, [process(3 * megabyte), process(megabyte, key: "8:1", name: "editor")]))
            ).samples.last)
        #expect(sample.start == at(0))
        #expect(sample.diskBytes == 10 * megabyte)
        #expect(sample.programs == ["writer": 3 * megabyte, "editor": megabyte])
        #expect(sample.visibleBytes == 4 * megabyte)
        #expect(sample.unattributedBytes == 6 * megabyte)
    }

    @Test func smallWritersCountWithoutBeingListed() {
        let sample = history(
            (0, reading(0)),
            (300, reading(5 * megabyte, [process(400_000), process(500_000, key: "8:1", name: "editor")]))
        ).samples.last
        #expect(sample?.programs == [:])
        #expect(sample?.visibleBytes == 900_000)
        #expect(sample?.unattributedBytes == 4_100_000)
    }

    @Test func processesOfOneNameAddUpBeforeTheListingLimit() {
        let workers = (10..<16).map { process(megabyte / 2, key: "\($0):1", name: "compiler") }
        let sample = history((0, reading(0)), (300, reading(0, workers))).samples.last
        #expect(sample?.programs == ["compiler": 3 * megabyte])
        #expect(sample?.unattributedBytes == 0)
    }

    @Test func aReusedProcessIdIsANewProcessCreditedWithAllItWrote() {
        let history = history(
            (0, reading(0, [process(10 * gigabyte)])),
            (300, reading(0, [process(2 * megabyte, key: "7:2")])))
        #expect(history.samples.last?.programs == ["writer": 2 * megabyte])
        #expect(history.baseline?.processes == ["7:2": 2 * megabyte])
    }

    @Test func aProcessTotalThatFallsCountsNothing() {
        let sample = history((0, reading(0, [process(gigabyte)])), (300, reading(0, [process(megabyte)]))).samples.last
        #expect(sample?.visibleBytes == 0)
    }

    @Test func aLongGapRestartsTheProcessBaseline() {
        var history = history((0, reading(0, [process(0)])), (7_200, reading(gigabyte, [process(50 * gigabyte)])))
        #expect(history.samples.last == DiskSample(start: at(0), end: at(7_200), diskBytes: gigabyte))
        #expect(history.samples.last?.unattributedBytes == nil)
        history.add(reading(gigabyte, [process(50 * gigabyte)]), at: at(7_500))
        #expect(history.samples.last?.visibleBytes == 0)
    }

    @Test(arguments: [(900.0, true), (901.0, false)])
    func fifteenMinutesIsNotYetAGap(seconds: TimeInterval, isMeasured: Bool) {
        let sample = history((0, reading(0)), (seconds, reading(0, [process(megabyte)]))).samples.last
        #expect((sample?.programs != nil) == isMeasured)
    }

    @Test func theDriverCountsFromZeroAfterARestart() {
        let history = history(
            (0, reading(100, source: .driver)),
            (300, reading(40, source: .driver, boot: "boot-2")),
            // Already past the old total, which alone would hide the restart.
            (600, reading(90, source: .driver, boot: "boot-3")),
            (900, reading(95, source: .driver, boot: "boot-3")),
            (1_200, reading(20, source: .driver, boot: "boot-3")))
        #expect(history.samples.map(\.diskBytes) == [nil, 40, 90, 5, 20])
        #expect(history.diskBytes(since: at(0)) == 155)
    }

    @Test func aLifetimeTotalCarriesOnAcrossARestartAndNeverGoesNegative() {
        let history = history(
            (0, reading(100)), (300, reading(130, boot: "boot-2")), (600, reading(20, boot: "boot-2")))
        #expect(history.samples.map(\.diskBytes) == [nil, 30, 0])
    }

    @Test func totalsFromTwoSourcesAreNotCompared() {
        let sample = history((0, reading(100)), (300, reading(900, [process(megabyte)], source: .driver))).samples.last
        #expect(sample?.diskBytes == nil)
        #expect(sample?.unattributedBytes == nil)
        #expect(sample?.programs == ["writer": megabyte])
    }

    @Test func aWindowCountsFromItsFirstReading() {
        let history = history((0, reading(0)), (100, reading(10)), (200, reading(15)))
        #expect(history.diskBytes(since: at(0)) == 15)
        #expect(history.diskBytes(since: at(50)) == 5)
        #expect(history.diskBytes(since: at(300)) == 0)
    }

    @Test func aDayOfSamplesIsKeptAndNoMore() {
        var history = DiskHistory()
        for step in 0...600 { history.add(reading(UInt64(step)), at: at(Double(step) * 300)) }
        #expect(history.samples.count == 289)
        #expect(history.samples.first?.end == at(600 * 300 - 86_400))
        #expect(history.diskBytes(since: at(600 * 300 - 86_400)) == 288)
    }

    @Test func aClockSetBackStartsOver() {
        let history = history((0, reading(0)), (600, reading(10)), (300, reading(20)))
        #expect(history.samples.map(\.end) == [at(0), at(300)])
        #expect(history.samples.last?.start == nil)
    }
}

/// Gives prepared readings in order, then fails.
private final class StubReader: DiskReader, @unchecked Sendable {
    private var readings: [DiskReading]

    init(_ readings: [DiskReading]) { self.readings = readings }

    // Only ever called from inside the recorder, one call at a time.
    func read() throws -> DiskReading {
        guard !readings.isEmpty else { throw DiskReadError.noCounter }
        return readings.removeFirst()
    }
}

@Suite final class DiskRecorderTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: DiskHistoryStore { DiskHistoryStore(directory: folder.appending(path: "sub")) }

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func samplesSurviveARelaunch() async throws {
        let first = DiskRecorder(reader: StubReader([reading(0, [process(0)])]), store: store, now: { at(0.1) })
        try await first.sample()
        let second = DiskRecorder(
            reader: StubReader([reading(9 * megabyte, [process(4 * megabyte)])]), store: store, now: { at(300.7) })
        let history = try await second.sample()
        #expect(history.samples.last?.programs == ["writer": 4 * megabyte])
        #expect(history.samples.last?.unattributedBytes == 5 * megabyte)
        #expect(store.load() == history)
    }

    @Test func aFailedReadingLeavesTheHistoryAsItWas() async throws {
        let recorder = DiskRecorder(reader: StubReader([reading(5)]), store: store, now: { at(0) })
        let history = try await recorder.sample()
        await #expect(throws: DiskReadError.noCounter) { try await recorder.sample() }
        #expect(await recorder.history == history)
        #expect(store.load() == history)
    }

    @Test func aSampleThatCannotBeSavedIsStillKeptInMemory() async throws {
        try Data().write(to: folder)
        let recorder = DiskRecorder(reader: StubReader([reading(5)]), store: store, now: { at(0) })
        await #expect(throws: (any Error).self) { try await recorder.sample() }
        #expect(await recorder.history.samples.count == 1)
    }

    @Test func aMissingOrDamagedFileReadsAsEmptyAndIsReplaced() async throws {
        #expect(store.load() == DiskHistory())
        try store.save(DiskHistory())
        for damaged in ["{", "{}", #"{"samples":"x"}"#] {
            try Data(damaged.utf8).write(to: store.url)
            #expect(store.load() == DiskHistory())
        }
        let recorder = DiskRecorder(reader: StubReader([reading(5)]), store: store, now: { at(0) })
        try await recorder.sample()
        #expect(store.load().samples.count == 1)
    }
}
