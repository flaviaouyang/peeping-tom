import Foundation

/// One run of a command that blocks no thread while it waits, and ends the command when it takes too long or the task
/// is cancelled.
///
/// Unchecked, since the compiler can't see that everything it holds is touched only on its queue.
final class DockerCommand: @unchecked Sendable {
    /// How long the command has to end by itself before it is killed.
    private static let grace: TimeInterval = 1

    private let queue = DispatchQueue(label: "io.github.flaviaouyang.peeping-tom.docker")
    private let process = Process()
    private let pipe = Pipe()
    private let timeout: TimeInterval
    private var output = Data()
    private var hasClosedOutput = false
    private var hasExited = false
    /// Why the command was stopped, or nil while it wasn't.
    private var failure: (any Error)?
    private var continuation: CheckedContinuation<[String], any Error>?

    /// Prepares a run.
    ///
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Its arguments.
    ///   - timeout: The most seconds it may take to both close its output and exit.
    init(_ executable: String, _ arguments: [String], timeout: TimeInterval) {
        self.timeout = timeout
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
    }

    /// Runs the command; call it once.
    ///
    /// - Returns: The lines it printed.
    /// - Throws: `DockerError` when it fails or takes too long, or `CancellationError` when the task is cancelled.
    func run() async throws -> [String] {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { self.start(continuation) }
            }
        } onCancel: {
            queue.async { self.stop(CancellationError()) }
        }
    }

    private func start(_ continuation: CheckedContinuation<[String], any Error>) {
        if let failure { return continuation.resume(throwing: failure) }
        self.continuation = continuation
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            self.queue.async { self.receive(chunk) }
        }
        process.terminationHandler = { _ in self.queue.async { self.exited() } }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            return finish(throwing: error)
        }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.stop(DockerError.timedOut) }
    }

    private func receive(_ chunk: Data) {
        output.append(chunk)
        guard chunk.isEmpty else { return }
        hasClosedOutput = true
        finishIfDone()
    }

    private func exited() {
        process.terminationHandler = nil
        hasExited = true
        finishIfDone()
    }

    /// Ends the command, politely at first. Before `start` it only leaves the reason, and after the end it does nothing.
    private func stop(_ error: any Error) {
        guard failure == nil else { return }
        failure = error
        guard continuation != nil else { return }
        // A plugin the command started can hold the output open after it.
        if hasExited { return finishIfDone() }
        process.terminate()
        queue.asyncAfter(deadline: .now() + Self.grace) {
            guard self.continuation != nil else { return }
            // `Process` collects the exit status when it comes, so nothing waits for it here.
            if self.process.isRunning { kill(self.process.processIdentifier, SIGKILL) }
            self.finish(throwing: error)
        }
    }

    private func finishIfDone() {
        guard hasExited, hasClosedOutput || failure != nil else { return }
        if let failure { return finish(throwing: failure) }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            return finish(throwing: DockerError.failed)
        }
        let lines = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        finish { $0.resume(returning: lines) }
    }

    private func finish(throwing error: any Error) {
        finish { $0.resume(throwing: error) }
    }

    private func finish(_ resume: (CheckedContinuation<[String], any Error>) -> Void) {
        pipe.fileHandleForReading.readabilityHandler = nil
        if let continuation { resume(continuation) }
        continuation = nil
    }
}
