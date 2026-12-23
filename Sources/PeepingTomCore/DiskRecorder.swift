import Foundation

/// Keeps the disk history in a file.
public struct DiskHistoryStore: Sendable {
    /// Where the history is saved.
    public let url: URL

    /// Creates a store.
    ///
    /// - Parameter directory: The folder to save in; it is created when needed.
    public init(directory: URL = .applicationSupportDirectory.appending(path: "PeepingTom")) {
        url = directory.appending(path: "disk-history.json")
    }

    /// Reads the saved history.
    ///
    /// - Returns: The history, empty when the file is missing or damaged.
    public func load() -> DiskHistory {
        (try? JSONDecoder().decode(DiskHistory.self, from: Data(contentsOf: url))) ?? DiskHistory()
    }

    /// Saves the history, replacing the file in one step.
    ///
    /// - Parameter history: The history to save.
    /// - Throws: An error when the file can't be written.
    public func save(_ history: DiskHistory) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(history).write(to: url, options: .atomic)
    }
}

/// Takes samples of disk writes and saves them, one at a time and off the main thread.
public actor DiskRecorder {
    /// The last day of samples.
    public private(set) var history: DiskHistory
    private let reader: any DiskReader
    private let store: DiskHistoryStore
    private let causes: any DiskCauseFinding
    private let now: @Sendable () -> Date

    /// Creates a recorder that carries on from the saved history.
    ///
    /// - Parameters:
    ///   - reader: Reads the running totals.
    ///   - store: Where the history is saved.
    ///   - causes: Looks for known causes of a program's writes.
    ///   - now: Gives the current time.
    public init(
        reader: any DiskReader = SystemDiskReader(), store: DiskHistoryStore = DiskHistoryStore(),
        causes: any DiskCauseFinding = DockerCauses(), now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.reader = reader
        self.store = store
        self.causes = causes
        self.now = now
        history = store.load()
    }

    /// Takes one sample and saves it.
    ///
    /// - Returns: The history with the new sample.
    /// - Throws: An error when the totals can't be read or the task is cancelled, which leaves the history as it was,
    ///   or when it can't be saved, which keeps the new sample in `history`.
    @discardableResult public func sample() throws -> DiskHistory {
        let reading = try reader.read()
        try Task.checkCancellation()
        history.add(reading, at: now())
        try store.save(history)
        return history
    }

    /// Judges the history now and saves which alerts were given. May run `docker`, so it can take a while.
    ///
    /// - Parameter limits: The amounts that call for attention.
    /// - Returns: The report. It is returned even when saving fails; `sample()` reports that.
    /// - Throws: `CancellationError` when the task is cancelled, which records and saves nothing, so an alert nobody
    ///   saw stays due.
    public func judge(by limits: DiskLimits = .standard) async throws -> DiskReport {
        let now = now()
        // Judge the history as it is once the causes are in, since a sample may have been added meanwhile.
        let found = await history.causes(at: now, limits: limits, from: causes)
        try Task.checkCancellation()
        let report = history.judge(at: now, limits: limits, causes: found)
        try? store.save(history)
        return report
    }
}
