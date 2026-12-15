import Foundation

/// Finds every job on this Mac and joins it with live state from `launchctl`. Read-only.
public struct JobCatalog: Sendable {
    /// Runs a command and returns its standard output, or `nil` if it fails.
    public typealias Runner = @Sendable (_ executable: String, _ arguments: [String]) -> String?

    private let runner: Runner
    private let userID: uid_t
    private let directory: @Sendable (JobSource) -> URL?

    /// Creates a catalog.
    ///
    /// - Parameters:
    ///   - userID: User whose GUI domain is read; defaults to the current user.
    ///   - directory: Plist folder for each source; tests point it at fixtures.
    ///   - runner: Command runner; tests pass a fake.
    public init(
        userID: uid_t = getuid(),
        directory: @escaping @Sendable (JobSource) -> URL? = \.directory,
        runner: @escaping Runner = JobCatalog.run
    ) {
        self.userID = userID
        self.directory = directory
        self.runner = runner
    }

    /// Loads all jobs from the given sources.
    ///
    /// - Parameter sources: Sources to read; defaults to all of them.
    /// - Returns: Jobs sorted by source, then label.
    public func load(sources: [JobSource] = JobSource.allCases) -> [Job] {
        let launchctl = "/bin/launchctl"
        let userStatus = Launchctl.list(runner(launchctl, ["list"]) ?? "")
        let systemStatus = Launchctl.printServices(runner(launchctl, ["print", "system"]) ?? "")
        let userOverrides = Launchctl.disabledOverrides(runner(launchctl, ["print-disabled", "gui/\(userID)"]) ?? "")
        let systemOverrides = Launchctl.disabledOverrides(runner(launchctl, ["print-disabled", "system"]) ?? "")

        var jobs: [Job] = []
        for source in sources {
            if source == .cron {
                jobs += Crontab.jobs(from: runner("/usr/bin/crontab", ["-l"]) ?? "")
                continue
            }
            guard let directory = directory(source) else { continue }
            let status = source.isDaemon ? systemStatus : userStatus
            let overrides = source.isDaemon ? systemOverrides : userOverrides
            for url in Self.plists(in: directory) {
                guard var job = LaunchdPlist.job(at: url, source: source) else { continue }
                job.status = status[job.label]
                // `launchctl list` covers only the GUI (Aqua) session; agents limited to other sessions are unknown.
                let visible = source.isDaemon || job.sessionTypes.map { $0.contains("Aqua") } ?? true
                job.isLoaded = status.isEmpty || !visible ? nil : job.status != nil
                job.isDisabled = overrides[job.label] ?? job.isDisabled
                job.origin = JobOrigin.name(for: job.command)
                jobs.append(job)
            }
        }
        let order = Dictionary(uniqueKeysWithValues: JobSource.allCases.enumerated().map { ($1, $0) })
        return jobs.sorted { (order[$0.source]!, $0.label) < (order[$1.source]!, $1.label) }
    }

    /// Reads one job's live state again, so an action never relies on a stale process ID.
    ///
    /// - Parameter job: A launchd job; cron jobs have no live state.
    /// - Returns: The job's status now, or `nil` if it is not loaded or is a cron job.
    public func currentStatus(of job: Job) -> JobStatus? {
        guard job.source != .cron else { return nil }
        let statuses =
            job.source.isDaemon
            ? Launchctl.printServices(runner("/bin/launchctl", ["print", "system"]) ?? "")
            : Launchctl.list(runner("/bin/launchctl", ["list"]) ?? "")
        return statuses[job.label]
    }

    private static func plists(in directory: URL) -> [URL] {
        let contents =
            (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return contents.filter { $0.pathExtension == "plist" }
    }

    /// Runs a command, returning standard output when it exits with status 0.
    ///
    /// - Parameters:
    ///   - executable: Absolute path of the program.
    ///   - arguments: Its arguments.
    /// - Returns: Standard output, or `nil` if it could not run or failed.
    public static func run(_ executable: String, _ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
