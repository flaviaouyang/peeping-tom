import Foundation

/// Finds where a job comes from: the app it runs from, or the project folder that holds what it runs.
enum JobOrigin {
    /// The origin of a command: the first of its absolute paths that lies in an app or in a project.
    ///
    /// A project is a git repository under the home folder. Those in hidden folders, such as `~/.nvm`, are tools
    /// that run a job rather than where it comes from, so they are skipped.
    ///
    /// - Parameters:
    ///   - command: The program and its arguments.
    ///   - home: The user's home folder.
    /// - Returns: The app's name without its extension or the project folder's name, or `nil` if neither is found.
    ///
    /// For example, `/Applications/Example.app/Contents/MacOS/updater` gives "Example", and
    /// `/usr/bin/python3 ~/Projects/photo-archive/backup.py` gives "photo-archive".
    static func name(
        for command: [String], home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String? {
        let homeParts = home.standardizedFileURL.pathComponents
        for path in command where path.hasPrefix("/") {
            let parts = URL(filePath: path).standardizedFileURL.pathComponents
            if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
            guard parts.starts(with: homeParts) else { continue }
            if let project = project(in: home, along: Array(parts.dropFirst(homeParts.count))) { return project }
        }
        return nil
    }

    /// The innermost git repository on a path under the home folder, unless it is in a hidden folder.
    private static func project(in home: URL, along parts: [String]) -> String? {
        for count in stride(from: parts.count, to: 0, by: -1) {
            let folders = parts.prefix(count)
            let git = home.appending(path: folders.joined(separator: "/")).appending(path: ".git")
            guard FileManager.default.fileExists(atPath: git.path) else { continue }
            return folders.contains { $0.hasPrefix(".") } ? nil : folders.last
        }
        return nil
    }
}
