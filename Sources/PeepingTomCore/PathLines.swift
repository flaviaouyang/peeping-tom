import Foundation

/// How a file path is set in a column of fixed-width characters, as the approved frames set long paths.
public enum PathLines {
    /// Splits a path into lines: whole if it fits, else its folder, then the file's name. A folder too long for
    /// a line breaks after a separator; a folder part or name too long for a line alone is cut by characters,
    /// never at a hyphen, as is a path at the root.
    ///
    /// - Parameters:
    ///   - path: The path as shown, such as `~/Library/LaunchAgents/com.example.sync-notes.plist`.
    ///   - columns: Characters that fit on a line.
    /// - Returns: The lines, which joined give back the path.
    ///
    /// For example, in 30 columns `~/Library/LaunchAgents/com.example.sync-notes.plist` gives
    /// `~/Library/LaunchAgents/` and `com.example.sync-notes.plist`.
    public static func lines(_ path: String, columns: Int) -> [String] {
        guard columns > 0, path.count > columns else { return [path] }
        let folder = path.lastIndex(of: "/").map { path[...$0] } ?? ""
        let name = path[folder.endIndex...]
        // A file at the root would leave "/" alone on a line.
        guard folder.count > 1 else { return chunks(path[...], columns: columns) }
        return fill(parts(of: folder), columns: columns) + chunks(name, columns: columns)
    }

    /// The folder's parts, each ending in a separator.
    private static func parts(of folder: Substring) -> [Substring] {
        var parts: [Substring] = []
        var start = folder.startIndex
        for index in folder.indices where folder[index] == "/" {
            let end = folder.index(after: index)
            parts.append(folder[start..<end])
            start = end
        }
        return parts
    }

    /// Puts as many parts on each line as fit, cutting a part too long for a line alone.
    private static func fill(_ parts: [Substring], columns: Int) -> [String] {
        var lines: [String] = []
        var line = ""
        for part in parts {
            if line.count + part.count <= columns {
                line += part
                continue
            }
            if !line.isEmpty { lines.append(line) }
            let cut = chunks(part, columns: columns)
            lines += cut.dropLast()
            line = cut.last ?? ""
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// Cuts text into lines of at most `columns` characters.
    private static func chunks(_ text: Substring, columns: Int) -> [String] {
        stride(from: 0, to: text.count, by: columns).map { start in
            let from = text.index(text.startIndex, offsetBy: start)
            let to = text.index(from, offsetBy: columns, limitedBy: text.endIndex) ?? text.endIndex
            return String(text[from..<to])
        }
    }
}
