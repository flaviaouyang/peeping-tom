import Foundation

/// Home folders macOS guards with a privacy prompt. The paths a job names are never probed there, so checking its
/// logs and its project doesn't raise the prompt.
public enum GuardedFolders {
    /// Where a path leads once its links are followed.
    public enum Destination: Equatable, Sendable {
        /// The absolute path, without links or `..`.
        case path(String)
        /// In a guarded folder, which was not touched to find out.
        case guarded
        /// Nowhere: its links go round in circles.
        case endless
    }

    private static let names = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents"]
    private static let maxLinks = 32

    /// Follows a path one folder at a time, checking each before reading it, so a path or a link that leads into a
    /// guarded folder is found without touching that folder. Foundation's own path functions read the disk for
    /// paths with `..`, so they can't be used here.
    ///
    /// - Parameters:
    ///   - path: An absolute path.
    ///   - home: The user's home folder.
    ///   - readLink: Gives what a link points to, or `nil` for anything else; tests pass their own.
    /// - Returns: Where the path leads, whether or not anything is there.
    public static func follow(
        _ path: String, home: URL = FileManager.default.homeDirectoryForCurrentUser,
        readLink: (String) -> String? = { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) }
    ) -> Destination {
        // The home folder itself may be behind a link, so compare with where it really is.
        guard case .path(let home) = walk(home.path, guarding: [], readLink: readLink) else { return .endless }
        return walk(path, guarding: names.map { "\(home)/\($0)".lowercased() }, readLink: readLink)
    }

    /// Walks a path from the root. Guarded folders are in lower case, as the Mac's file system ignores case.
    private static func walk(
        _ path: String, guarding folders: [String], readLink: (String) -> String?
    ) -> Destination {
        var pending = Array(path.split(separator: "/").reversed())
        var walked = ""
        var links = 0
        while let name = pending.popLast() {
            if name == "." { continue }
            if name == ".." {
                walked = String(walked[..<(walked.lastIndex(of: "/") ?? walked.startIndex)])
                continue
            }
            let next = "\(walked)/\(name)"
            if folders.contains(next.lowercased()) { return .guarded }
            guard let target = readLink(next) else {
                walked = next
                continue
            }
            links += 1
            if links > maxLinks { return .endless }
            if target.hasPrefix("/") { walked = "" }
            pending += target.split(separator: "/").reversed()
        }
        return .path(walked.isEmpty ? "/" : walked)
    }
}
