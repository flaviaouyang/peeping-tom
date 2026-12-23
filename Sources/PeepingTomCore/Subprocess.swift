import Foundation

/// One run of a command that blocks no thread while it waits, and ends the command when it takes too long or the task
/// is cancelled.
///
/// Unchecked, since the compiler can't see that everything it holds is touched only on its queue.
final class Subprocess: @unchecked Sendable {
    /// What a command printed, and how it ended.
    struct Output: Equatable, Sendable {
        /// How a command ended.
        enum End: Sendable {
            /// It exited without a failure, or answered everything its conversation asked.
            case finished
            /// It exited with a failure, or was killed by something else.
            case failed
            /// It took too long and was stopped; it may have printed something first.
            case timedOut
        }

        /// The lines of its standard output.
        var lines: [String]
        /// The lines of its standard error, empty unless they were asked for.
        var errors: [String] = []
        /// How it ended.
        var end: End = .finished
    }

    /// Why the command was ended before it exited by itself.
    private enum Stop {
        case answered, timedOut, cancelled
    }

    /// How long the command has to end by itself before it is killed.
    private static let grace: TimeInterval = 1

    private let queue = DispatchQueue(label: "io.github.flaviaouyang.peeping-tom.subprocess")
    private let process = Process()
    private let outputPipe = Pipe()
    private let errorPipe: Pipe?
    private let inputPipe: Pipe?
    private let timeout: TimeInterval
    private var conversation: RPCConversation?
    private var output = Data()
    private var errors = Data()
    /// The start of a line whose end hasn't arrived; kept only for a conversation.
    private var partialLine = Data()
    /// The pipes the command still holds open.
    private var openPipes: Int
    private var hasExited = false
    /// Why the command was stopped, or nil while it wasn't.
    private var stopped: Stop?
    private var continuation: CheckedContinuation<Output, any Error>?

    /// Prepares a run.
    ///
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Its arguments.
    ///   - environment: Its environment, or nil for this process's.
    ///   - directory: The folder it runs in, or nil for this process's.
    ///   - conversation: What to ask over its input and output, or nil to give it no input.
    ///   - keepsErrors: Whether to keep its standard error.
    ///   - timeout: The most seconds it may take to both close its output and exit.
    init(
        _ executable: String, _ arguments: [String], environment: [String: String]? = nil, directory: URL? = nil,
        conversation: RPCConversation? = nil, keepsErrors: Bool = false, timeout: TimeInterval
    ) {
        self.timeout = timeout
        self.conversation = conversation
        inputPipe = conversation == nil ? nil : Pipe()
        errorPipe = keepsErrors ? Pipe() : nil
        openPipes = keepsErrors ? 2 : 1
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }
        process.standardInput = inputPipe ?? FileHandle.nullDevice
        process.standardOutput = outputPipe
        process.standardError = errorPipe ?? FileHandle.nullDevice
    }

    /// Runs the command; call it once.
    ///
    /// - Returns: What it printed and how it ended.
    /// - Throws: An error when it can't start, or `CancellationError` when the task is cancelled.
    func run() async throws -> Output {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { self.start(continuation) }
            }
        } onCancel: {
            queue.async { self.stop(.cancelled) }
        }
    }

    private func start(_ continuation: CheckedContinuation<Output, any Error>) {
        if stopped != nil { return continuation.resume(throwing: CancellationError()) }
        self.continuation = continuation
        read(outputPipe) { self.receive($0) }
        if let errorPipe { read(errorPipe) { self.errors.append($0) } }
        process.terminationHandler = { _ in self.queue.async { self.exited() } }
        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            return finish { $0.resume(throwing: error) }
        }
        if let inputPipe, let conversation {
            // Writing to a command that has already gone must fail, not end this app.
            _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            send([conversation.opening])
        }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.stop(.timedOut) }
    }

    private func read(_ pipe: Pipe, _ receive: @escaping (Data) -> Void) {
        // Runs only on the queue, like everything else here.
        nonisolated(unsafe) let receive = receive
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            self.queue.async {
                receive(chunk)
                guard chunk.isEmpty else { return }
                self.openPipes -= 1
                self.finishIfDone()
            }
        }
    }

    private func receive(_ chunk: Data) {
        output.append(chunk)
        guard conversation != nil, stopped == nil else { return }
        partialLine.append(chunk)
        guard chunk.contains(UInt8(ascii: "\n")) else { return }
        let lines = partialLine.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        partialLine = Data(lines.last ?? Data())
        for line in lines.dropLast() {
            switch conversation?.receive(String(decoding: line, as: UTF8.self)) {
            case .send(let messages): send(messages)
            case .finish: return stop(.answered)
            case .wait, nil: break
            }
        }
    }

    private func send(_ messages: [String]) {
        // A failure means the command has gone, which its exit reports.
        try? inputPipe?.fileHandleForWriting.write(contentsOf: Data(messages.map { $0 + "\n" }.joined().utf8))
    }

    private func exited() {
        process.terminationHandler = nil
        hasExited = true
        finishIfDone()
    }

    /// Ends the command, politely at first. Before `start` it only leaves the reason, and after the end it does nothing.
    private func stop(_ reason: Stop) {
        guard stopped == nil else { return }
        stopped = reason
        guard continuation != nil else { return }
        // Something the command started can hold the output open after it.
        if hasExited { return finishIfDone() }
        if reason == .answered {
            // A server exits by itself when its input ends.
            try? inputPipe?.fileHandleForWriting.close()
            queue.asyncAfter(deadline: .now() + Self.grace) { self.terminate() }
        } else {
            terminate()
        }
    }

    private func terminate() {
        guard continuation != nil else { return }
        if process.isRunning { process.terminate() }
        queue.asyncAfter(deadline: .now() + Self.grace) {
            guard self.continuation != nil else { return }
            // `Process` collects the exit status when it comes, so nothing waits for it here.
            if self.process.isRunning { kill(self.process.processIdentifier, SIGKILL) }
            self.finishStopped()
        }
    }

    private func finishIfDone() {
        guard hasExited, openPipes == 0 || stopped != nil else { return }
        if stopped != nil { return finishStopped() }
        finish(process.terminationReason == .exit && process.terminationStatus == 0 ? .finished : .failed)
    }

    private func finishStopped() {
        if stopped == .cancelled { return finish { $0.resume(throwing: CancellationError()) } }
        finish(stopped == .answered ? .finished : .timedOut)
    }

    private func finish(_ end: Output.End) {
        let result = Output(lines: Self.lines(output), errors: Self.lines(errors), end: end)
        finish { $0.resume(returning: result) }
    }

    private func finish(_ resume: (CheckedContinuation<Output, any Error>) -> Void) {
        outputPipe.fileHandleForReading.readabilityHandler = nil
        errorPipe?.fileHandleForReading.readabilityHandler = nil
        if let continuation { resume(continuation) }
        continuation = nil
    }

    private static func lines(_ data: Data) -> [String] {
        String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }
}
