import CDiskSMART
import Darwin
import Foundation
import IOKit

/// A running total of the bytes the whole disk has taken.
public struct DiskCounter: Codable, Equatable, Sendable {
    /// Where a total comes from. Totals from different sources can't be compared.
    public enum Source: String, Codable, Sendable {
        /// The disk's own SMART health log, counted over its lifetime.
        case smart
        /// The macOS storage driver, counted since the Mac started.
        case driver
    }

    /// Where the total comes from.
    public var source: Source
    /// Bytes written so far.
    public var bytes: UInt64

    /// Creates a total.
    ///
    /// - Parameters:
    ///   - source: Where the total comes from.
    ///   - bytes: Bytes written so far.
    public init(source: Source, bytes: UInt64) {
        self.source = source
        self.bytes = bytes
    }
}

/// A live process and the bytes it has written to disk since it started.
public struct ProcessWrites: Equatable, Sendable {
    /// Process id and start time, so a reused id is a new process.
    public var key: String
    /// Short process name.
    public var name: String
    /// Bytes written since the process started.
    public var bytes: UInt64

    /// Creates a process's total.
    ///
    /// - Parameters:
    ///   - key: Process id and start time, so a reused id is a new process.
    ///   - name: Short process name.
    ///   - bytes: Bytes written since the process started.
    public init(key: String, name: String, bytes: UInt64) {
        self.key = key
        self.name = name
        self.bytes = bytes
    }
}

/// Every running total read at one moment.
public struct DiskReading: Equatable, Sendable {
    /// Identifies the time since the Mac last started, or nil when unknown.
    public var bootSession: String?
    /// The whole disk's total.
    public var counter: DiskCounter
    /// The processes this user may inspect.
    public var processes: [ProcessWrites]

    /// Creates a reading.
    ///
    /// - Parameters:
    ///   - bootSession: Identifies the time since the Mac last started, or nil when unknown.
    ///   - counter: The whole disk's total.
    ///   - processes: The processes this user may inspect.
    public init(bootSession: String?, counter: DiskCounter, processes: [ProcessWrites]) {
        self.bootSession = bootSession
        self.counter = counter
        self.processes = processes
    }
}

/// Why the disk's writes couldn't be read.
public enum DiskReadError: Error, Equatable {
    /// Neither SMART nor the storage driver gave a total.
    case noCounter
    /// macOS listed no process that can be read.
    case noProcesses
}

/// Reads the running totals of disk writes.
public protocol DiskReader: Sendable {
    /// Reads every total now.
    ///
    /// - Returns: The totals.
    /// - Throws: An error when the disk or the processes can't be read.
    func read() throws -> DiskReading
}

/// Reads this Mac's startup disk hardware, `disk0`, and its processes. Changes nothing.
public struct SystemDiskReader: DiskReader {
    private static let disk = "disk0"

    /// Creates a reader.
    public init() {}

    public func read() throws -> DiskReading {
        guard let counter = Self.counter(smart: Self.smartBytes, driver: Self.driverBytes) else {
            throw DiskReadError.noCounter
        }
        let processes = Self.processes()
        // An empty list would make every process look new, with all its past writes, at the next sample.
        guard !processes.isEmpty else { throw DiskReadError.noProcesses }
        return DiskReading(bootSession: Self.bootSession(), counter: counter, processes: processes)
    }

    /// Takes the SMART total, or the driver's when the disk gives none.
    ///
    /// - Parameters:
    ///   - smart: Reads the SMART total.
    ///   - driver: Reads the storage driver's total.
    /// - Returns: The total, or nil when neither answers.
    static func counter(smart: () -> UInt64?, driver: () -> UInt64?) -> DiskCounter? {
        smart().map { DiskCounter(source: .smart, bytes: $0) }
            ?? driver().map { DiskCounter(source: .driver, bytes: $0) }
    }

    /// Reads the bytes the disk has taken in its lifetime, from SMART.
    ///
    /// - Returns: The total, or nil when the disk has no NVMe health log.
    static func smartBytes() -> UInt64? {
        withMedia { media in
            var bytes: UInt64 = 0
            return disk_smart_bytes_written(media, &bytes) ? bytes : nil
        }
    }

    /// Reads the bytes the storage driver has written since the Mac started.
    ///
    /// - Returns: The total, or nil when the driver keeps no statistics.
    static func driverBytes() -> UInt64? {
        withMedia { media in
            let statistics = IORegistryEntrySearchCFProperty(
                media, kIOServicePlane, "Statistics" as CFString, kCFAllocatorDefault,
                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
            return ((statistics as? [String: Any])?["Bytes (Write)"] as? NSNumber)?.uint64Value
        }
    }

    private static func withMedia(_ body: (io_registry_entry_t) -> UInt64?) -> UInt64? {
        let media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, disk))
        guard media != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(media) }
        return body(media)
    }

    /// Reads the disk writes of every process this user may inspect. Processes of other users, root's
    /// included, are skipped: their writes show only in the disk's total.
    ///
    /// - Returns: One entry per readable live process.
    static func processes() -> [ProcessWrites] {
        // Room for processes that start between the two calls.
        var pids = [pid_t](repeating: 0, count: max(Int(proc_listallpids(nil, 0)), 0) * 2)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        return pids.prefix(max(count, 0)).compactMap(process)
    }

    private static func process(_ pid: pid_t) -> ProcessWrites? {
        var usage = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { return nil }
        var name = [UInt8](repeating: 0, count: 256)
        let length = Int(proc_name(pid, &name, UInt32(name.count)))
        guard length > 0 else { return nil }
        return ProcessWrites(
            key: "\(pid):\(usage.ri_proc_start_abstime)", name: String(decoding: name.prefix(length), as: UTF8.self),
            bytes: usage.ri_diskio_byteswritten)
    }

    private static func bootSession() -> String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0 else { return nil }
        var value = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &value, &size, nil, 0) == 0 else { return nil }
        return String(decoding: value.prefix { $0 != 0 }, as: UTF8.self)
    }
}
