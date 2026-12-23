import Foundation
import Synchronization

/// A known, harmless reason for writes, found in a program's own records.
public struct DiskCause: Codable, Equatable, Sendable {
    /// Where a cause was found.
    public enum Source: String, Codable, Sendable {
        /// The program's own log.
        case log
        /// What the program answers when asked, such as its list of images.
        case records
    }

    /// What happened, as a sentence without the full stop.
    public var reason: String
    /// The most bytes it can account for.
    public var size: UInt64
    /// Where it was found.
    public var source: Source

    /// Creates a cause.
    ///
    /// - Parameters:
    ///   - reason: What happened, as a sentence without the full stop.
    ///   - size: The most bytes it can account for.
    ///   - source: Where it was found.
    public init(reason: String, size: UInt64, source: Source = .records) {
        self.reason = reason
        self.size = size
        self.source = source
    }
}

/// Looks for known causes of a program's writes.
public protocol DiskCauseFinding: Sendable {
    /// Looks for a cause.
    ///
    /// - Parameters:
    ///   - program: The process name, as macOS gives it.
    ///   - since: Start of the window to look in.
    /// - Returns: The cause, or nil when none is known.
    /// - Throws: An error when the check fails.
    func cause(of program: String, since: Date) throws -> DiskCause?
}

/// Why a `docker` command gave nothing.
public enum DockerError: Error, Equatable {
    /// No `docker` executable is in the usual places.
    case notFound
    /// It ran longer than the timeout.
    case timedOut
    /// It exited with a failure, for example because Docker isn't running.
    case failed
}

/// The known causes of Docker's writes: Docker Desktop preparing an update, and images and build cache Docker
/// added. Only reads; blocks while `docker` runs, so call it off the main thread.
public struct DockerCauses: DiskCauseFinding {
    /// Runs `docker` with the given arguments and returns the lines it printed.
    public typealias Runner = @Sendable (_ arguments: [String]) throws -> [String]

    private static let updateMark = "[com.docker.backend.updater] copy /Applications/Docker.app"
    // Preparing an update writes a little under this each time.
    private static let updateBytes: UInt64 = 4_700_000_000
    // Docker writes somewhat more than the images and cache it leaves behind.
    private static let imageWriteFactor = 1.5
    private static let units = ["B": 1.0, "kB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
    private static let timeout: TimeInterval = 20

    private let logDirectory: URL
    private let docker: Runner

    /// Creates a finder.
    ///
    /// - Parameters:
    ///   - logDirectory: The folder of Docker Desktop's logs.
    ///   - docker: Runs `docker`.
    public init(
        logDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Containers/com.docker.docker/Data/log/host"),
        docker: @escaping Runner = { try DockerCauses.runDocker($0) }
    ) {
        self.logDirectory = logDirectory
        self.docker = docker
    }

    public func cause(of program: String, since: Date) throws -> DiskCause? {
        // Process names as macOS gives them, which cuts them at 31 characters.
        switch program {
        case "com.docker.backend": try update(since: since)
        case "com.apple.Virtualization.Virtua": try images(since: since)
        default: nil
        }
    }

    /// While an update waits to be installed, every start of Docker Desktop copies and patches the whole app again.
    private func update(since: Date) throws -> DiskCause? {
        let files = try FileManager.default.contentsOfDirectory(
            at: logDirectory, includingPropertiesForKeys: [.contentModificationDateKey])
        var count = 0
        for file in files where file.lastPathComponent.hasPrefix("com.docker.backend.log") {
            let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            guard let modified, modified >= since else { continue }
            // Not memory-mapped: Docker can cut the log short meanwhile, and reading past its end would crash.
            let text = String(decoding: try Data(contentsOf: file), as: UTF8.self)
            count += text.split(whereSeparator: \.isNewline).count { line in
                guard line.contains(Self.updateMark), let date = Self.date(line.dropFirst()) else { return false }
                return date >= since
            }
        }
        guard count > 0 else { return nil }
        let times = count == 1 ? "once" : "\(count) times"
        return DiskCause(
            reason: "Docker Desktop prepared its waiting update \(times); installing it stops this",
            size: UInt64(count) * Self.updateBytes, source: .log)
    }

    private func images(since: Date) throws -> DiskCause? {
        var names: [String] = []
        var bytes = 0.0
        let ids = Set(try docker(["image", "ls", "--quiet"])).subtracting([""]).sorted()
        if !ids.isEmpty {
            for image in Self.objects(try docker(["image", "inspect", "--format", "{{json .}}"] + ids)) {
                // The creation time of a pulled image is its publisher's build time.
                guard let tagged = (image["Metadata"] as? [String: Any])?["LastTagTime"] as? String,
                    let date = Self.date(tagged[...]), date >= since,
                    let size = (image["Size"] as? NSNumber)?.doubleValue, size > 0
                else { continue }
                names += (image["RepoTags"] as? [String] ?? []).prefix(1)
                bytes += size
            }
        }
        for entry in Self.objects(try docker(["buildx", "du", "--format", "json"])) {
            guard let created = entry["CreatedAt"] as? String, let date = Self.date(created[...]), date >= since,
                let size = (entry["Size"] as? String).flatMap(Self.size)
            else { continue }
            bytes += size
        }
        guard let total = UInt64(exactly: (bytes * Self.imageWriteFactor).rounded()), total > 0 else { return nil }
        let more = names.count > 2 ? " and \(names.count - 2) more" : ""
        let reason =
            names.isEmpty
            ? "Docker ran a build" : "Docker pulled or built \(names.prefix(2).joined(separator: ", "))\(more)"
        return DiskCause(reason: reason, size: total)
    }

    private static func objects(_ lines: [String]) -> [[String: Any]] {
        lines.compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    /// Reads a UTC time as Docker writes it, to the second: `yyyy-MM-dd`, a space or `T`, then `HH:mm:ss`.
    static func date(_ text: Substring) -> Date? {
        let parts = text.prefix(19).split { "-: T".contains($0) }.compactMap { Int($0) }
        guard parts.count == 6 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(
            from: DateComponents(
                year: parts[0], month: parts[1], day: parts[2], hour: parts[3], minute: parts[4], second: parts[5]))
    }

    /// Reads a size as Docker prints it, a number and a decimal unit such as `1.039GB`.
    static func size(_ text: String) -> Double? {
        let number = text.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(number), let unit = units[String(text.dropFirst(number.count))] else { return nil }
        return value * unit
    }

    /// Runs the installed `docker`, found by absolute path, never through a shell or `PATH`.
    ///
    /// - Parameter arguments: Its arguments.
    /// - Returns: The lines it printed.
    /// - Throws: `DockerError` when it is missing, fails or runs longer than 20 seconds.
    public static func runDocker(_ arguments: [String]) throws -> [String] {
        let places = [
            "/usr/local/bin/docker", "/opt/homebrew/bin/docker",
            FileManager.default.homeDirectoryForCurrentUser.appending(path: ".docker/bin/docker").path,
        ]
        guard let path = places.first(where: FileManager.default.isExecutableFile) else { throw DockerError.notFound }
        return try run(path, arguments, timeout: timeout)
    }

    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> [String] {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        // Read as it comes, and give up by the clock: a plugin `docker` started can hold the pipe open after it.
        let output = Output()
        let finished = DispatchSemaphore(value: 0)
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard chunk.isEmpty else { return output.data.withLock { $0.append(chunk) } }
            handle.readabilityHandler = nil
            finished.signal()
        }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }
        try process.run()
        guard finished.wait(timeout: .now() + timeout) == .success else {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            throw DockerError.timedOut
        }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw DockerError.failed }
        let data = output.data.withLock { $0 }
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }

    private final class Output: Sendable {
        let data = Mutex(Data())
    }
}
