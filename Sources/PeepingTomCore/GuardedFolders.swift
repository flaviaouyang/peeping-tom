import Foundation

/// Home folders macOS guards with a privacy prompt. Nothing in them is probed while jobs load, so loading never
/// raises the prompt.
public enum GuardedFolders {
    private static let names = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"]

    /// Whether a path is one of the guarded folders or inside one.
    ///
    /// - Parameters:
    ///   - path: An absolute path.
    ///   - home: The user's home folder.
    /// - Returns: `true` for a path that must not be probed.
    public static func contain(
        _ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool {
        names.contains { "\(path)/".hasPrefix(home.appending(path: $0).path + "/") }
    }
}
