import Foundation

/// A vendor's command-line tool: where it is, how it runs and what its failures mean.
///
/// The app asks these tools and never reads their sign-ins itself.
struct UsageTool: Sendable {
    /// One run of the tool.
    struct Call: Equatable, Sendable {
        /// Its arguments.
        var arguments: [String]
        /// What to ask over its input and output, or nil to give it no input.
        var conversation: RPCConversation?
    }

    /// Finds the executable; nil when the tool isn't installed.
    var find: @Sendable () -> String?
    /// Runs the executable at a path.
    var run: @Sendable (_ executable: String, _ call: Call) async throws -> Subprocess.Output

    /// The longest a tool may take, in seconds.
    private static let timeout: TimeInterval = 30

    /// The installed tool, found by absolute path, never through a shell or `PATH`.
    ///
    /// - Parameters:
    ///   - name: The executable's name.
    ///   - otherPlaces: Where else it can be, after the usual folders; `~` is the home folder.
    /// - Returns: The tool.
    static func installed(_ name: String, otherPlaces: [String] = []) -> UsageTool {
        let folders = ["~/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "~/.npm-global/bin"]
        let places = (folders.map { "\($0)/\(name)" } + otherPlaces).map { NSString(string: $0).expandingTildeInPath }
        return UsageTool(
            find: { firstExecutable(in: places) },
            run: { executable, call in
                try await Subprocess(
                    executable, call.arguments, environment: environment(for: executable), directory: workFolder(),
                    conversation: call.conversation, keepsErrors: true, timeout: timeout
                ).run()
            })
    }

    /// Finds the first path that is an executable file; a folder is not one.
    static func firstExecutable(in places: [String]) -> String? {
        places.first { path in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && !isFolder.boolValue
                && FileManager.default.isExecutableFile(atPath: path)
        }
    }

    /// This process's environment with a `PATH` that has `node`, which a tool installed with npm needs: an app opened
    /// from Finder has only the system's folders in its own.
    static func environment(for executable: String) -> [String: String] {
        let folder = URL(filePath: executable).deletingLastPathComponent().path
        let path = [folder, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        return ProcessInfo.processInfo.environment.merging(["PATH": path.joined(separator: ":")]) { $1 }
    }

    /// An empty folder to run in, so that a tool finds no project and looks into none of the user's folders.
    private static func workFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "io.github.flaviaouyang.peeping-tom.usage")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Runs the tool.
    ///
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - call: What to run.
    /// - Returns: What it printed, or nil when it couldn't start.
    /// - Throws: `CancellationError` when the task is cancelled.
    func output(_ executable: String, _ call: Call) async throws -> Subprocess.Output? {
        do {
            let output = try await run(executable, call)
            try Task.checkCancellation()
            return output
        } catch let error as CancellationError {
            throw error
        } catch {
            return nil
        }
    }

    /// Says what a tool's failure means, from its own words.
    ///
    /// - Parameter text: The error it gave.
    /// - Returns: `signedOut`, `outOfDate`, or `notAnswering` when the words say neither.
    static func failure(_ text: String) -> UsageState {
        let text = text.lowercased()
        let signedOut = [
            "not signed in", "not logged in", "not logged into", "authentication required", "sign in again",
            "please run /login", "agy login",
        ]
        let outOfDate = [
            "unknown command", "unknown subcommand", "unknown option", "unknown flag", "unknown variant",
            "unrecognized subcommand", "unexpected argument", "flag provided but not defined", "method not found",
        ]
        if signedOut.contains(where: text.contains) { return .signedOut }
        return outOfDate.contains(where: text.contains) ? .outOfDate : .notAnswering
    }

    /// Says what a run without a usable answer means.
    ///
    /// - Parameter output: What the tool printed, or nil when it couldn't start.
    /// - Returns: The state. A tool that finished without a failure, but gave nothing the app knows, is out of date, as is one that
    ///   printed more than the app holds.
    static func failure(_ output: Subprocess.Output?) -> UsageState {
        guard let output else { return .notAnswering }
        if output.end == .tooLong { return .outOfDate }
        let state = failure((output.errors + output.lines).joined(separator: "\n"))
        return state == .notAnswering && output.end == .finished ? .outOfDate : state
    }

    /// Writes a plan's identifier as a name: `max` as `Max`.
    ///
    /// - Parameter identifier: The vendor's word, or nil.
    /// - Returns: The name, or nil when the vendor doesn't know it either.
    static func planName(_ identifier: String?) -> String? {
        guard let identifier, !identifier.isEmpty, identifier != "unknown" else { return nil }
        return identifier.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
