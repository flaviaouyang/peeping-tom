import Foundation

/// Finds where a job comes from: the project folder that holds what it runs, or the app it runs from.
enum JobOrigin {
    /// Apps whose programs run other people's scripts, so they say nothing about where a job comes from.
    private static let toolApps: Set<String> = ["Xcode", "Xcode-beta", "Python"]
    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh"]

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
        let home = home.standardizedFileURL
        for path in paths(in: command, home: home) + [workingDirectory].compactMap({ $0 }) {
            let url = URL(filePath: path).standardizedFileURL
            if let origin = project(holding: url, home: home) ?? app(holding: url) { return origin }
        }
        return nil
    }

    /// The absolute paths among a command's arguments, `--option=/path` included. A shell's `-c` string is split
    /// into its words, where `~/` is the home folder.
    private static func paths(in command: [String], home: URL) -> [String] {
        let isShell = command.first.map { shells.contains(URL(filePath: $0).lastPathComponent) } ?? false
        let words = command.enumerated().flatMap { index, argument -> [String] in
            let flag = index > 0 ? command[index - 1] : ""
            guard isShell, flag.hasPrefix("-"), !flag.hasPrefix("--"), flag.hasSuffix("c") else { return [argument] }
            return Job.shellSteps(argument).joined().map { $0.hasPrefix("~/") ? home.path + $0.dropFirst() : $0 }
        }
        return words.compactMap { word in
            if word.hasPrefix("/") { return word }
            guard word.hasPrefix("-"), let equals = word.firstIndex(of: "=") else { return nil }
            let value = String(word[word.index(after: equals)...])
            return value.hasPrefix("/") ? value : nil
        }
    }

    /// The innermost git repository holding a path under the home folder, unless it is in a hidden folder.
    private static func project(holding url: URL, home: URL) -> String? {
        let homeParts = home.pathComponents
        let parts = url.pathComponents
        guard parts.starts(with: homeParts), !GuardedFolders.contain(url.path, home: home) else { return nil }
        let inner = parts.dropFirst(homeParts.count)
        // Other apps keep their data in Library; projects don't live there.
        guard inner.first != "Library" else { return nil }
        for count in stride(from: inner.count, to: 0, by: -1) {
            let folders = inner.prefix(count)
            let git = home.appending(path: folders.joined(separator: "/")).appending(path: ".git")
            guard FileManager.default.fileExists(atPath: git.path) else { continue }
            return folders.contains { $0.hasPrefix(".") } ? nil : folders.last
        }
        return nil
    }

    /// The outermost app holding a path, unless it is one that runs other people's scripts.
    private static func app(holding url: URL) -> String? {
        let bundle = url.pathComponents.first { $0.count > 4 && $0.lowercased().hasSuffix(".app") }
        guard let name = bundle?.dropLast(4), !toolApps.contains(String(name)) else { return nil }
        return String(name)
    }
}
