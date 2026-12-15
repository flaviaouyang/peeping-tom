import Foundation

/// Finds where a job comes from: the project folder that holds what it runs, or the app it runs from.
enum JobOrigin {
    /// Apps whose programs run other people's scripts, so they say nothing about where a job comes from.
    private static func isToolApp(_ name: Substring) -> Bool {
        name == "Python" || name == "Xcode" || name.hasPrefix("Xcode-")
    }
    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish"]

    /// The origin of a command: the first of its absolute paths that lies in a project or in an app.
    ///
    /// A project is a git repository under the home folder. Those in hidden folders, such as `~/.nvm`, are tools
    /// that run a job rather than where it comes from, so they are skipped, as are apps such as Xcode. Folders
    /// macOS guards with a privacy prompt are never probed, so a project in one isn't found.
    ///
    /// - Parameters:
    ///   - command: The program and its arguments.
    ///   - workingDirectory: The folder the job runs in, which counts after the command's own paths.
    ///   - home: The user's home folder.
    /// - Returns: The project folder's name or the app's name without its extension, or `nil` if neither is found.
    ///
    /// For example, `/Applications/Example.app/Contents/MacOS/updater` gives "Example", and
    /// `/usr/bin/python3 ~/Projects/photo-archive/backup.py` gives "photo-archive".
    static func name(
        for command: [String], workingDirectory: String? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String? {
        for path in paths(in: command, home: home) + [workingDirectory].compactMap({ $0 }) {
            if let origin = project(holding: path, home: home) ?? app(holding: path) { return origin }
        }
        return nil
    }

    /// The absolute paths among a command's arguments, `--option=/path` included. A shell's `-c` string is split
    /// into its words, where `~/` and `$HOME/` are the home folder.
    private static func paths(in command: [String], home: URL) -> [String] {
        let words = command.enumerated().flatMap { index, argument -> [String] in
            let flag = index > 0 ? command[index - 1] : ""
            let isShell = command.prefix(index).contains { shells.contains(URL(filePath: $0).lastPathComponent) }
            guard isShell, flag.hasPrefix("-"), !flag.hasPrefix("--"), flag.hasSuffix("c") else { return [argument] }
            return Job.shellSteps(argument).joined().map { word in
                guard let prefix = ["~/", "$HOME/", "${HOME}/"].first(where: word.hasPrefix) else { return word }
                return "\(home.path)/\(word.dropFirst(prefix.count))"
            }
        }
        return words.compactMap { word in
            if word.hasPrefix("/") { return word }
            guard word.hasPrefix("-"), let equals = word.firstIndex(of: "=") else { return nil }
            let value = String(word[word.index(after: equals)...])
            return value.hasPrefix("/") ? value : nil
        }
    }

    /// The innermost git repository holding a path under the home folder, unless it is in a hidden folder.
    private static func project(holding path: String, home: URL) -> String? {
        guard path.hasPrefix(home.path + "/"), case .path(let path) = GuardedFolders.follow(path, home: home),
            case .path(let home) = GuardedFolders.follow(home.path, home: home), path.hasPrefix(home + "/")
        else { return nil }
        let inner = path.dropFirst(home.count).split(separator: "/").map(String.init)
        // Other apps keep their data in Library; projects don't live there.
        guard inner.first != "Library" else { return nil }
        for count in stride(from: inner.count, to: 0, by: -1) {
            let folders = inner.prefix(count)
            let git = "\(home)/\(folders.joined(separator: "/"))/.git"
            // Unlike fileExists, this doesn't follow a link, which could lead into a guarded folder.
            guard (try? FileManager.default.attributesOfItem(atPath: git)) != nil else { continue }
            return folders.contains { $0.hasPrefix(".") } ? nil : folders.last
        }
        return nil
    }

    /// The outermost app holding a path, unless it is one that runs other people's scripts.
    private static func app(holding path: String) -> String? {
        let bundle = path.split(separator: "/").first { $0.count > 4 && $0.lowercased().hasSuffix(".app") }
        guard let name = bundle?.dropLast(4), !isToolApp(name) else { return nil }
        return String(name)
    }
}
