import Foundation

/// One run of a command that blocks no thread while it waits, and ends the command, with everything it started, when it
/// takes too long or the task is cancelled.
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
            /// It printed more than the app holds and was stopped; what it printed is dropped.
            case tooLong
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
        case answered, timedOut, tooLong, cancelled
    }

    /// The most bytes kept of its standard output, and of its standard error.
    static let maxOutput = 4 << 20
    /// The most bytes in one line of a conversation.
    static let maxLine = 2 << 20
    /// How long the command has to end by itself before it is killed.
    private static let grace: TimeInterval = 1
    /// The time between two looks at whether everything has ended.
    private static let pollInterval: TimeInterval = 0.01

    private let queue = DispatchQueue(label: "io.github.flaviaouyang.peeping-tom.subprocess")
    private let executable: String
    private let arguments: [String]
    private let environment: [String: String]
    private let directory: URL?
    /// The command and what it started, or nil before it starts.
    private var group: ProcessGroup?
    /// Tells when the command exits.
    private var exitSource: (any DispatchSourceProcess)?
    /// Read the pipes, on the queue.
    private var readSources: [any DispatchSourceRead] = []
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
    private var isTerminating = false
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
        self.executable = executable
        self.arguments = arguments
        self.environment = environment ?? ProcessInfo.processInfo.environment
        self.directory = directory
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
        let group: ProcessGroup
        do {
            group = try ProcessGroup(
                executable, arguments, environment: environment, directory: directory,
                input: inputPipe?.fileHandleForReading.fileDescriptor,
                output: outputPipe.fileHandleForWriting.fileDescriptor,
                errors: errorPipe?.fileHandleForWriting.fileDescriptor)
        } catch {
            return finish { $0.resume(throwing: error) }
        }
        self.group = group
        // Only the command holds its ends now, so they close with it.
        try? inputPipe?.fileHandleForReading.close()
        try? outputPipe.fileHandleForWriting.close()
        try? errorPipe?.fileHandleForWriting.close()
        read(outputPipe) { self.receive($0) }
        if let errorPipe { read(errorPipe) { if self.fits($0, after: self.errors) { self.errors.append($0) } } }
        let source = DispatchSource.makeProcessSource(identifier: group.id, eventMask: .exit, queue: queue)
        source.setEventHandler { self.exited() }
        exitSource = source
        source.activate()
        if let inputPipe, let conversation {
            // Writing to a command that has already gone must fail, not end this app.
            _ = fcntl(inputPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            send([conversation.opening])
        }
        queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.stop(.timedOut) }
    }

    /// Reads a pipe on the queue, one chunk at a time: what hasn't been read yet waits in the pipe, and once that is
    /// full the command waits too.
    private func read(_ pipe: Pipe, _ receive: @escaping (Data) -> Void) {
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        // Runs only on the queue, like everything else here.
        nonisolated(unsafe) let receive = receive
        source.setEventHandler { [unowned source] in
            // A chunk handled before this one may have ended the reading.
            guard !source.isCancelled else { return }
            var buffer = [UInt8](repeating: 0, count: 64 << 10)
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            if count > 0 { return receive(Data(buffer[..<count])) }
            if count < 0, errno == EAGAIN || errno == EINTR { return }
            source.cancel()
            self.openPipes -= 1
            self.finishIfDone()
        }
        // The descriptor stays open until the source has let go of it.
        source.setCancelHandler { _ = pipe }
        readSources.append(source)
        source.activate()
    }

    private func stopReading() {
        readSources.forEach { $0.cancel() }
        readSources = []
    }

    /// Whether there is room for more output; without it the command is stopped.
    private func fits(_ chunk: Data, after kept: Data) -> Bool {
        if kept.count + chunk.count > Self.maxOutput { stop(.tooLong) }
        return stopped != .tooLong && kept.count + chunk.count <= Self.maxOutput
    }

    private func receive(_ chunk: Data) {
        guard fits(chunk, after: output) else { return }
        output.append(chunk)
        guard conversation != nil, stopped == nil else { return }
        partialLine.append(chunk)
        guard chunk.contains(UInt8(ascii: "\n")) else {
            if partialLine.count > Self.maxLine { stop(.tooLong) }
            return
        }
        let lines = partialLine.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        partialLine = Data(lines.last ?? Data())
        if lines.contains(where: { $0.count > Self.maxLine }) { return stop(.tooLong) }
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
        // Lets go of this run, which the handler holds.
        exitSource?.cancel()
        exitSource = nil
        hasExited = true
        // The run was given up before the command ended.
        guard continuation != nil else {
            group?.collect()
            return
        }
        // Something the command started can outlive it.
        if stopped != nil { terminate() } else { finishIfDone() }
    }

    /// Ends the command, politely at first. Before `start` it only leaves the reason, and after the end it does nothing.
    private func stop(_ reason: Stop) {
        guard stopped == nil else { return }
        stopped = reason
        guard continuation != nil else { return }
        if reason == .tooLong { stopReading() }
        if reason == .answered, !hasExited {
            // A server exits by itself when its input ends.
            try? inputPipe?.fileHandleForWriting.close()
            queue.asyncAfter(deadline: .now() + Self.grace) { self.terminate() }
        } else {
            terminate()
        }
    }

    /// Ends the command and everything it started, then the run.
    private func terminate() {
        guard continuation != nil, !isTerminating else { return }
        isTerminating = true
        group?.send(SIGTERM)
        queue.asyncAfter(deadline: .now() + Self.grace) {
            if self.continuation != nil { self.group?.send(SIGKILL) }
        }
        finishOnceGone(by: .now() + 2 * Self.grace)
    }

    /// Ends the run once nothing of the command is left, or at the deadline if macOS can't end it.
    private func finishOnceGone(by deadline: DispatchTime) {
        let isGone = hasExited && group?.isRunning == false
        guard isGone || .now() >= deadline else {
            queue.asyncAfter(deadline: .now() + Self.pollInterval) { self.finishOnceGone(by: deadline) }
            return
        }
        // A command that still runs is collected when it exits.
        if hasExited { group?.collect() }
        finishStopped()
    }

    private func finishIfDone() {
        guard hasExited, openPipes == 0, stopped == nil, continuation != nil, let group else { return }
        finish(group.collect() ? .finished : .failed)
    }

    private func finishStopped() {
        if stopped == .cancelled { return finish { $0.resume(throwing: CancellationError()) } }
        if stopped == .tooLong { return finish { $0.resume(returning: Output(lines: [], end: .tooLong)) } }
        finish(stopped == .answered ? .finished : .timedOut)
    }

    private func finish(_ end: Output.End) {
        let result = Output(lines: Self.lines(output), errors: Self.lines(errors), end: end)
        finish { $0.resume(returning: result) }
    }

    private func finish(_ resume: (CheckedContinuation<Output, any Error>) -> Void) {
        stopReading()
        if let continuation { resume(continuation) }
        continuation = nil
    }

    private static func lines(_ data: Data) -> [String] {
        String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
    }
}
