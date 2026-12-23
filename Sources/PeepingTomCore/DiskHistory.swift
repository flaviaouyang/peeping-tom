import Foundation

/// What the disk and each program wrote between two readings.
public struct DiskSample: Codable, Equatable, Sendable {
    /// The time of the reading before, or nil for a first reading, which has nothing to compare with.
    public var start: Date?
    /// The time of this reading.
    public var end: Date
    /// Bytes the whole disk took, or nil when unknown.
    public var diskBytes: UInt64?
    /// Bytes written by each program that wrote at least `DiskHistory.minimumProgramBytes`, by process name,
    /// or nil when unknown: at a first reading, or after a gap.
    public var programs: [String: UInt64]?
    /// Bytes written by all the programs too small to list.
    public var smallProgramBytes: UInt64

    /// Creates a sample.
    ///
    /// - Parameters:
    ///   - start: The time of the reading before, or nil for a first reading.
    ///   - end: The time of this reading.
    ///   - diskBytes: Bytes the whole disk took, or nil when unknown.
    ///   - programs: Bytes written by each listed program, by process name, or nil when unknown.
    ///   - smallProgramBytes: Bytes written by all the programs too small to list.
    public init(
        start: Date?, end: Date, diskBytes: UInt64? = nil, programs: [String: UInt64]? = nil,
        smallProgramBytes: UInt64 = 0
    ) {
        self.start = start
        self.end = end
        self.diskBytes = diskBytes
        self.programs = programs
        self.smallProgramBytes = smallProgramBytes
    }

    /// Bytes written by every program that can be read, or nil when unknown.
    public var visibleBytes: UInt64? { programs?.values.reduce(smallProgramBytes, clampedSum) }

    /// Bytes the disk took that no readable program accounts for, or nil when unknown: the system's own
    /// processes, and any that started and ended between two readings.
    public var unattributedBytes: UInt64? {
        guard let diskBytes, let visibleBytes else { return nil }
        return diskBytes - min(diskBytes, visibleBytes)
    }
}

/// The last day of disk writes, with the totals the next reading is compared with.
public struct DiskHistory: Codable, Equatable, Sendable {
    /// How long samples are kept.
    public static let span: TimeInterval = 24 * 3_600
    /// The longest time between two readings that still says when each program wrote.
    public static let maximumInterval: TimeInterval = 15 * 60
    /// The least a program must write between two readings to be listed by name. Keeps the saved history small,
    /// since it is rewritten at every sample.
    public static let minimumProgramBytes: UInt64 = 1_000_000

    /// The totals at the last reading.
    struct Baseline: Codable, Equatable, Sendable {
        var date: Date
        var bootSession: String?
        var counter: DiskCounter
        /// Bytes written by each live process, by key.
        var processes: [String: UInt64]
    }

    /// The samples of the last day, oldest first.
    public private(set) var samples: [DiskSample] = []
    private(set) var baseline: Baseline?
    /// The alerts already given; optional so that a file saved without it still loads.
    var ledger: DiskAlertLedger?

    /// Creates an empty history.
    public init() {}

    /// Adds a reading, and drops samples more than a day old.
    ///
    /// Writes are summed by process name, so many short-lived processes of one program count together. A process
    /// first seen now is credited with all it has written, since it started after the last reading. After a gap
    /// longer than `maximumInterval` only the disk's bytes are known.
    ///
    /// - Parameters:
    ///   - reading: The totals now.
    ///   - now: The time of the reading.
    public mutating func add(_ reading: DiskReading, at now: Date) {
        samples.append(sample(reading, at: now))
        // Samples from the future are left by a clock that has since been set back.
        samples.removeAll { $0.end < now - Self.span || $0.end > now }
        baseline = Baseline(
            date: now, bootSession: reading.bootSession, counter: reading.counter,
            processes: Dictionary(reading.processes.map { ($0.key, $0.bytes) }) { _, last in last })
    }

    /// Bytes the disk took from the earliest reading at or after a time to the latest.
    ///
    /// - Parameter since: Start of the window.
    /// - Returns: Bytes written; 0 with fewer than two readings in the window.
    public func diskBytes(since: Date) -> UInt64 {
        samples.lazy.filter { ($0.start ?? .distantPast) >= since }.compactMap(\.diskBytes).reduce(0, clampedSum)
    }

    private func sample(_ reading: DiskReading, at now: Date) -> DiskSample {
        guard let baseline, baseline.date <= now else { return DiskSample(start: nil, end: now) }
        var sample = DiskSample(
            start: baseline.date, end: now, diskBytes: Self.diskBytes(from: baseline, to: reading))
        guard now.timeIntervalSince(baseline.date) <= Self.maximumInterval else { return sample }

        var programs: [String: UInt64] = [:]
        for process in reading.processes {
            let before = baseline.processes[process.key] ?? 0
            guard process.bytes > before else { continue }
            programs[process.name] = clampedSum(programs[process.name] ?? 0, process.bytes - before)
        }
        sample.programs = programs.filter { $0.value >= Self.minimumProgramBytes }
        sample.smallProgramBytes = programs.values.filter { $0 < Self.minimumProgramBytes }.reduce(0, clampedSum)
        return sample
    }

    /// Bytes the disk took since the last reading.
    ///
    /// - Parameters:
    ///   - baseline: The last reading's totals.
    ///   - reading: The totals now.
    /// - Returns: Bytes written, or nil when the two totals come from different sources.
    private static func diskBytes(from baseline: Baseline, to reading: DiskReading) -> UInt64? {
        let (before, now) = (baseline.counter, reading.counter)
        guard before.source == now.source else { return nil }
        // The driver counts from zero at each start of the Mac, so all it shows after one is new.
        if now.source == .driver, baseline.bootSession != reading.bootSession || now.bytes < before.bytes {
            return now.bytes
        }
        return now.bytes - min(now.bytes, before.bytes)
    }
}

/// Adds two byte counts, stopping at the largest number instead of trapping on a damaged file.
func clampedSum(_ first: UInt64, _ second: UInt64) -> UInt64 {
    let (sum, overflow) = first.addingReportingOverflow(second)
    return overflow ? .max : sum
}
