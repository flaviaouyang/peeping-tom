import Foundation

/// Home folders macOS guards with a privacy prompt. Nothing in them is probed while jobs load, so loading never
/// raises the prompt.
public enum GuardedFolders {
    private static let names = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"]

    /// Whether a path is one of the guarded folders or inside one, whatever its letter case, as the Mac's file
    /// system ignores it.
    ///
    /// - Parameters:
    ///   - path: An absolute path.
    ///   - home: The user's home folder.
    /// - Returns: `true` for a path that must not be probed.
    public static func contain(
        _ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        names.contains { "\(path)/".lowercased().hasPrefix(home.appending(path: $0).path.lowercased() + "/") }
    }

    /// Follows the links on a path under the home folder one at a time, so a link into a guarded folder is found
    /// without touching what it points to.
    ///
    /// - Parameters:
    ///   - path: An absolute path.
    ///   - home: The user's home folder.
    /// - Returns: The path without links, or `nil` if it leads into a guarded folder or its links never end. A path
    ///   outside the home folder comes back as it is.
    public static func resolve(
        _ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String? {
        var url = URL(filePath: path).standardizedFileURL
        for _ in 0..<32 {
            guard !contain(url.path, home: home) else { return nil }
            guard let next = followingFirstLink(in: url, home: home) else { return url.path }
            url = next
        }
        return nil
    }

    /// The path with its first link under the home folder replaced by what it points to, or `nil` without one.
    private static func followingFirstLink(in url: URL, home: URL) -> URL? {
        let homeParts = home.standardizedFileURL.pathComponents
        let parts = url.pathComponents
        guard parts.starts(with: homeParts) else { return nil }
        var folder = home.standardizedFileURL
        for index in homeParts.count..<parts.count {
            let item = folder.appending(path: parts[index])
            if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: item.path) {
                let start = target.hasPrefix("/") ? URL(filePath: target) : folder.appending(path: target)
                return parts[(index + 1)...].reduce(start) { $0.appending(path: $1) }.standardizedFileURL
            }
            folder = item
        }
        return nil
    }
}
