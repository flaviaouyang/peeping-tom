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

    /// Reads a number, or nil when it isn't one or lies outside a range. `true` and `false` are no numbers, though
    /// Foundation would read them as 1 and 0.
    static func number(_ value: Any?, in range: ClosedRange<Double>) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite, range.contains(number.doubleValue)
        else { return nil }
        return number.doubleValue
    }

    /// Reads a whole number, or nil when it isn't one or lies outside a range.
    static func integer(_ value: Any?, in range: ClosedRange<Int> = Int.min...Int.max) -> Int? {
        guard number(value, in: -Double.greatestFiniteMagnitude...Double.greatestFiniteMagnitude) != nil,
            let number = value as? Int, range.contains(number)
        else { return nil }
        return number
    }

    /// Reads a share in percent, from 0 to 100.
    static func percent(_ value: Any?) -> Double? { number(value, in: 0...100) }

    /// Reads a time in seconds since 1970, or nil when it isn't one before the year 2100.
    static func unixDate(_ value: Any?) -> Date? {
        number(value, in: 0...4_102_444_800).map { Date(timeIntervalSince1970: $0) }
    }
}
