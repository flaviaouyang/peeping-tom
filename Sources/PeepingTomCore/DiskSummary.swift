import Foundation

/// The amounts that call for attention. Reaching one counts as exceeding it.
public enum DiskLimit: CaseIterable, Sendable {
    /// One program's writes in the last hour.
    case programHour
    /// The whole disk's writes in the last hour.
    case diskHour
    /// The whole disk's writes in the last 24 hours.
    case diskDay

    /// The limit in bytes.
    public var bytes: UInt64 {
        switch self {
        case .programHour: 5_000_000_000
        case .diskHour: 50_000_000_000
        case .diskDay: 200_000_000_000
        }
    }
}

/// What the disk took in one hour of the last day.
public struct DiskHour: Equatable, Sendable {
    /// Start of the hour.
    public var start: Date
    /// Bytes the disk took in it.
    public var bytes: UInt64
}

/// One program's writes.
public struct DiskWriter: Equatable, Sendable {
    /// Process name.
    public var name: String
    /// Bytes written in the last 24 hours.
    public var dayBytes: UInt64
    /// Bytes written in the last hour, counting nothing from before a gap in the readings.
    public var hourBytes: UInt64
    /// `dayBytes` as a fraction of what the disk took in the last 24 hours, or nil when the disk's total is unknown.
    public var share: Double?
    /// About when its writes began within the last hour; only known for programs over their limit.
    public var since: Date?
}

/// What the head of the page says while something is over a limit.
public struct DiskSpike: Equatable, Sendable {
    /// The program that wrote the most among those over their limit, or nil when only the whole disk is over one.
    public var program: String?
    /// Bytes written in the last hour: by the program, or by the whole disk when there is none.
    public var bytes: UInt64
    /// About when the program's writes began within the last hour, or nil without a program.
    public var since: Date?
    /// A known cause of the program's writes, or nil when none was found. Only `DiskHistory.judge` fills it.
    public var cause: DiskCause?
}

/// The last day of disk writes, added up for the Disk page. Reading it changes nothing.
public struct DiskSummary: Equatable, Sendable {
    /// How many writers `topWriters` lists at most.
    public static let writerCount = 5
    private static let hour: TimeInterval = 3_600

    /// Bytes the disk took in the last hour.
    public var hourBytes: UInt64
    /// Bytes the disk took in the last 24 hours.
    public var dayBytes: UInt64
    /// The last 24 hours, one entry per hour, oldest first; the last ends at the time of the summary.
    public var hours: [DiskHour]
    /// The programs that wrote the most in the last 24 hours, the largest first.
    public var topWriters: [DiskWriter]
    /// Bytes the disk took in the last 24 hours that no readable program accounts for, those of gaps in the readings
    /// included.
    public var unnamedBytes: UInt64
    /// The part of `unnamedBytes` from gaps in the readings, when no program's writes are known.
    public var gapBytes: UInt64
    /// Whether any amount is known yet, which takes two readings.
    public var hasReadings: Bool
    /// The programs over their hourly limit, the largest in the last hour first.
    public var offenders: [DiskWriter]
    /// The limits now exceeded.
    public var exceeded: Set<DiskLimit>
    /// The head of the page while a limit is exceeded, otherwise nil.
    public var spike: DiskSpike?

    /// Whether any limit is exceeded, including a program's while both of the disk's are not.
    public var needsAttention: Bool { !exceeded.isEmpty }
    /// The hour with the most writes, or nil when nothing was written.
    public var busiestHour: DiskHour? { hours.filter { $0.bytes > 0 }.max { $0.bytes < $1.bytes } }

    /// Adds up a history.
    ///
    /// A sample's bytes count in the hour it started in, so the last bar equals the last hour's total. A program's
    /// writes in the last hour count only from samples after the latest gap or first reading.
    ///
    /// - Parameters:
    ///   - history: The samples.
    ///   - now: The time the windows end at.
    public init(history: DiskHistory, now: Date) {
        let samples = history.samples.filter { $0.end <= now }
        let dayStart = now - DiskHistory.span

        hasReadings = samples.contains { $0.diskBytes != nil }

        var buckets = [UInt64](repeating: 0, count: 24)
        var (unnamed, gaps): (UInt64, UInt64) = (0, 0)
        for sample in samples {
            guard let start = sample.start, start >= dayStart, let bytes = sample.diskBytes else { continue }
            let index = min(Int(start.timeIntervalSince(dayStart) / Self.hour), buckets.count - 1)
            buckets[index] = clampedSum(buckets[index], bytes)
            unnamed = clampedSum(unnamed, sample.unattributedBytes ?? bytes)
            if sample.programs == nil { gaps = clampedSum(gaps, bytes) }
        }
        (unnamedBytes, gapBytes) = (unnamed, gaps)
        hours = buckets.enumerated().map { DiskHour(start: dayStart + Double($0) * Self.hour, bytes: $1) }
        dayBytes = buckets.reduce(0, clampedSum)
        hourBytes = buckets[buckets.count - 1]

        let afterGap = samples.lastIndex { $0.programs == nil }.map { $0 + 1 } ?? 0
        let lastHour = samples[afterGap...].filter { $0.end >= now - Self.hour }
        let hourTotals = Self.totals(lastHour)
        let dayTotals = Self.totals(samples.filter { ($0.start ?? .distantPast) >= dayStart })
        let disk = dayBytes
        let writers = Set(dayTotals.keys).union(hourTotals.keys).map { name in
            let day = dayTotals[name] ?? 0
            return DiskWriter(
                name: name, dayBytes: day, hourBytes: hourTotals[name] ?? 0,
                share: disk > 0 ? min(Double(day) / Double(disk), 1) : nil)
        }
        topWriters = Array(
            writers.filter { $0.dayBytes > 0 }
                .sorted { ($1.dayBytes, $0.name) < ($0.dayBytes, $1.name) }
                .prefix(Self.writerCount))
        offenders = writers.filter { $0.hourBytes >= DiskLimit.programHour.bytes }
            .sorted { ($1.hourBytes, $0.name) < ($0.hourBytes, $1.name) }
            .map { writer in
                var writer = writer
                // Trickles of under a hundredth of the total don't count as the start of a spike.
                writer.since =
                    lastHour.first { ($0.programs?[writer.name] ?? 0) >= writer.hourBytes / 100 }?.start
                return writer
            }

        var exceeded: Set<DiskLimit> = []
        if !offenders.isEmpty { exceeded.insert(.programHour) }
        if hourBytes >= DiskLimit.diskHour.bytes { exceeded.insert(.diskHour) }
        if dayBytes >= DiskLimit.diskDay.bytes { exceeded.insert(.diskDay) }
        self.exceeded = exceeded

        if let leader = offenders.first {
            spike = DiskSpike(program: leader.name, bytes: leader.hourBytes, since: leader.since)
        } else if !exceeded.isEmpty {
            spike = DiskSpike(bytes: hourBytes)
        }
    }

    private static func totals(_ samples: [DiskSample]) -> [String: UInt64] {
        samples.reduce(into: [:]) { totals, sample in
            totals.merge(sample.programs ?? [:], uniquingKeysWith: clampedSum)
        }
    }
}
