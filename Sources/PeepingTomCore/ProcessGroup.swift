import Foundation

/// A command started at the head of a process group of its own, so that everything it starts can be ended with it.
///
/// The command stays uncollected until `collect()`, and until then macOS gives its number to no other process or
/// group: a signal can never reach a stranger. A process that leaves the group by itself is out of reach.
struct ProcessGroup {
    /// The command's process number, which is also the group's.
    let id: pid_t

    /// Starts a command.
    ///
    /// - Parameters:
    ///   - executable: Absolute path of the executable.
    ///   - arguments: Its arguments.
    ///   - environment: Its environment.
    ///   - directory: The folder it runs in, or nil for this process's.
    ///   - input: The file descriptor it reads, or nil for none.
    ///   - output: The file descriptor of its standard output.
    ///   - errors: The file descriptor of its standard error, or nil to drop it.
    /// - Throws: A `POSIXError` when it can't start.
    init(
        _ executable: String, _ arguments: [String], environment: [String: String], directory: URL?, input: Int32?,
        output: Int32, errors: Int32?
    ) throws {
        var actions: posix_spawn_file_actions_t?
        try Self.check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        for (descriptor, target, mode) in [(input, 0, O_RDONLY), (output, 1, O_WRONLY), (errors, 2, O_WRONLY)] {
            if let descriptor {
                try Self.check(posix_spawn_file_actions_adddup2(&actions, descriptor, Int32(target)))
            } else {
                try Self.check(posix_spawn_file_actions_addopen(&actions, Int32(target), "/dev/null", mode, 0))
            }
        }
        if let directory { try Self.check(posix_spawn_file_actions_addchdir_np(&actions, directory.path)) }

        var attributes: posix_spawnattr_t?
        try Self.check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        // It gets no other file of this process, and none of its signal settings.
        let flags =
            POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF
        try Self.check(posix_spawnattr_setflags(&attributes, Int16(flags)))
        try Self.check(posix_spawnattr_setpgroup(&attributes, 0))
        var signals = sigset_t()
        sigemptyset(&signals)
        try Self.check(posix_spawnattr_setsigmask(&attributes, &signals))
        sigfillset(&signals)
        sigdelset(&signals, SIGKILL)
        sigdelset(&signals, SIGSTOP)
        try Self.check(posix_spawnattr_setsigdefault(&attributes, &signals))

        let words = ([executable] + arguments).map { strdup($0) }
        let variables = environment.map { strdup("\($0)=\($1)") }
        defer { for text in words + variables { free(text) } }
        var id: pid_t = 0
        try Self.check(posix_spawn(&id, executable, &actions, &attributes, words + [nil], variables + [nil]))
        self.id = id
    }

    /// Whether any process of the group still runs. One that has exited but isn't collected doesn't count.
    var isRunning: Bool { kill(-id, 0) == 0 }

    /// Sends a signal to every process of the group. Call it only before `collect()`.
    ///
    /// - Parameter signal: The signal.
    func send(_ signal: Int32) { kill(-id, signal) }

    /// Collects the command once it has exited, which gives up its number; call it once.
    ///
    /// - Returns: Whether it exited by itself without a failure.
    @discardableResult func collect() -> Bool {
        var status: Int32 = 0
        while waitpid(id, &status, 0) == -1 { if errno != EINTR { return false } }
        // 0 means that no signal ended it and that its exit code was 0.
        return status == 0
    }

    private static func check(_ code: Int32) throws {
        if code != 0 { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EINVAL) }
    }
}
