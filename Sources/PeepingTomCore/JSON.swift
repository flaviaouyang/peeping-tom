import Foundation

/// Lenient reading of a tool's JSON, where one odd field must not lose the rest.
enum JSON {
    /// Reads an object, or nil when the text isn't one.
    static func object(_ text: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }

    /// Reads an ISO 8601 time, with or without fractions of a second.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let whole = text.replacing(/\.\d+/, with: "")
        return try? Date(whole, strategy: .iso8601)
    }

    /// Reads a time in seconds since 1970.
    static func unixDate(_ value: Any?) -> Date? {
        (value as? Double).map { Date(timeIntervalSince1970: $0) }
    }
}
