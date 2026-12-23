import Foundation

/// The amounts that call for attention. Reaching one counts as exceeding it.
public enum DiskLimit: CaseIterable, Sendable {
    /// One program's writes in the last hour.
    case programHour
    /// The whole disk's writes in the last hour.
    case diskHour
    /// The whole disk's writes in the last 24 hours.
    case diskDay
}

/// How much each limit allows, in whole gigabytes, as the user set it.
public struct DiskLimits: Equatable, Codable, Sendable {
    /// What a limit can be set to.
    public static let range = 1...10_000
    /// The limits until the user changes them.
    public static let standard = DiskLimits()

    private var programHour = 5
    private var diskHour = 50
    private var diskDay = 200

    private static let key = "diskLimits"

    /// Creates the standard limits.
    public init() {}

    /// Reads the saved limits; they are the standard ones if there are none or they can't be read.
    ///
    /// - Parameter defaults: Where they were saved.
    public init(defaults: UserDefaults) {
        let saved = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) }
        guard let saved, DiskLimit.allCases.allSatisfy({ Self.range.contains(saved[$0]) }) else { return }
        self = saved
    }

    /// Saves the limits for later launches.
    ///
    /// - Parameter defaults: Where to save them.
    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// A limit in gigabytes; what is set is moved into ``range``.
    ///
    /// - Parameter limit: The limit.
    public subscript(limit: DiskLimit) -> Int {
        get {
            switch limit {
            case .programHour: programHour
            case .diskHour: diskHour
            case .diskDay: diskDay
            }
        }
        set {
            let gigabytes = min(max(newValue, Self.range.lowerBound), Self.range.upperBound)
            switch limit {
            case .programHour: programHour = gigabytes
            case .diskHour: diskHour = gigabytes
            case .diskDay: diskDay = gigabytes
            }
        }
    }

    /// A limit in bytes.
    ///
    /// - Parameter limit: The limit.
    /// - Returns: The bytes.
    public func bytes(_ limit: DiskLimit) -> UInt64 { UInt64(self[limit]) * 1_000_000_000 }

    /// Reads an amount as typed: "50", "50 GB" or "50gb".
    ///
    /// - Parameter text: What was typed.
    /// - Returns: The gigabytes, or `nil` if the text isn't a whole number in ``range``.
    public static func gigabytes(_ text: String) -> Int? {
        let typed = text.lowercased().filter { !$0.isWhitespace }
        guard let match = typed.wholeMatch(of: /([0-9]+)(?:gb)?/), let amount = Int(match.1), range.contains(amount)
        else { return nil }
        return amount
    }
}
