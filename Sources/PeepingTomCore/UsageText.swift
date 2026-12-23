import Foundation

/// The words and amounts on the Usage page.
public enum UsageText {
    /// The vendor's product, as Settings and the page name it.
    ///
    /// - Parameter vendor: The vendor.
    /// - Returns: The name.
    public static func name(_ vendor: UsageVendor) -> String {
        switch vendor {
        case .claude: "Claude"
        case .antigravity: "Antigravity"
        case .chatGPT: "ChatGPT"
        }
    }

    /// The tool that is asked for the vendor's usage.
    ///
    /// - Parameter vendor: The vendor.
    /// - Returns: The name.
    public static func tool(_ vendor: UsageVendor) -> String {
        switch vendor {
        case .claude: "Claude Code"
        case .antigravity: "Antigravity"
        case .chatGPT: "Codex"
        }
    }

    /// A limit's name: "Session", "Weekly", "Fable", or for Antigravity, whose models each have both windows,
    /// "Gemini 5h" and "Gemini weekly".
    ///
    /// - Parameters:
    ///   - limit: The limit.
    ///   - vendor: Whose it is.
    /// - Returns: The name.
    public static func limit(_ limit: UsageLimit, of vendor: UsageVendor) -> String {
        guard let scope = limit.scope else { return limit.window == .session ? "Session" : "Weekly" }
        guard vendor == .antigravity else { return scope }
        return "\(scope) \(limit.window == .session ? "5h" : "weekly")"
    }

    /// How long until a moment, in its two largest units: "4d 15h", "2h 51m" or "12m".
    ///
    /// - Parameters:
    ///   - date: The moment.
    ///   - now: The current time.
    /// - Returns: The label, at least "1m".
    public static func timeLeft(until date: Date, now: Date) -> String {
        let minutes = minutes(in: date.timeIntervalSince(now))
        let (days, hours) = (minutes / 1_440, minutes / 60 % 24)
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return minutes % 60 > 0 ? "\(hours)h \(minutes % 60)m" : "\(hours)h" }
        return "\(minutes)m"
    }

    /// The whole minutes in a length of time, rounded up: at least 1, and at most a century's, so that no length is
    /// too large for the number.
    static func minutes(in seconds: TimeInterval) -> Int {
        Int(max(1, min((seconds / 60).rounded(.up), 52_560_000)))
    }

    /// A number of tokens: "950 tokens", "12.3K tokens", "8.4M tokens" or "1.2B tokens".
    ///
    /// - Parameter count: The number.
    /// - Returns: The label.
    public static func tokens(_ count: Int) -> String {
        if count == 1 { return "1 token" }
        guard count >= 1_000 else { return "\(count) tokens" }
        // Each unit ends where its amounts would round to 1000.0.
        let (size, unit) =
            count < 999_950 ? (1e3, "K") : count < 999_950_000 ? (1e6, "M") : (1e9, "B")
        return String(format: "%.1f%@ tokens", locale: Locale(identifier: "en_US_POSIX"), Double(count) / size, unit)
    }

    /// A date as the page writes it: "25 Dec", with the year from 300 days away, and "25 Dec, 23:59" with its time.
    ///
    /// - Parameters:
    ///   - date: The date.
    ///   - now: The current time.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read, or nil to leave the time out.
    /// - Returns: The label.
    public static func date(_ date: Date, now: Date, calendar: Calendar, style: ClockStyle? = nil) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        let day = abs(date.timeIntervalSince(now)) < 300 * 86_400 ? "d MMM" : "d MMM yyyy"
        formatter.dateFormat = style.map { "\(day), \($0.timeFormat)" } ?? day
        return formatter.string(from: date)
    }

    /// The limits a reset refills: "refills Session, Weekly and Fable".
    ///
    /// - Parameter clears: The vendor's words for them.
    /// - Returns: The line, or nil when there are none.
    public static func refills(_ clears: [String]) -> String? {
        let names = clears.map(limitName)
        guard let last = names.last else { return nil }
        let others = names.dropLast().joined(separator: ", ")
        return "refills \(others.isEmpty ? last : "\(others) and \(last)")"
    }

    /// Turns a vendor's word for a limit into the page's; a word it doesn't know is only tidied up.
    private static func limitName(_ word: String) -> String {
        switch word {
        case "session", "five_hour": return "Session"
        case "weekly", "weekly_all", "seven_day": return "Weekly"
        default:
            let words = word.replacing(#/^(weekly|seven_day)_/#, with: "").replacing("_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }
}
