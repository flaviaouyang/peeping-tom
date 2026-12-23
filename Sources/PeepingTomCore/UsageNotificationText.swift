import Foundation

/// What a notification about a vendor's usage says.
public struct UsageNotificationText: NotificationText, Equatable {
    /// Identifies the alert, so a repeat replaces the earlier notification.
    public var id: String
    /// The bold first line.
    public var title: String
    /// The rest; empty when nothing more is known.
    public var body: String

    /// Words an alert.
    ///
    /// - Parameters:
    ///   - alert: The alert.
    ///   - now: The current time.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read.
    public init(_ alert: UsageAlert, now: Date, calendar: Calendar, style: ClockStyle) {
        let vendor = UsageText.name(alert.vendor)
        switch alert.subject {
        case .limit(let limit):
            id = "usage:\(alert.vendor.rawValue):limit:\(limit.window.rawValue):\(limit.scope ?? "")"
            var name = UsageText.limit(limit, of: alert.vendor)
            // "Session" and "Weekly" are common words here; a model's name keeps its capital.
            if limit.scope == nil { name = name.lowercased() }
            title = "\(vendor) \(name): \(limit.wholePercent ?? 0)% used"
            body =
                limit.resetsAt.flatMap { $0 > now ? "It resets in \(Self.duration($0.timeIntervalSince(now)))." : nil }
                ?? ""
        case .reset(let reset, let readAt):
            let name = reset.title ?? "Limit reset"
            let expires = String(format: "%.0f", reset.expiresAt?.timeIntervalSince1970.rounded(.down) ?? 0)
            id = "usage:\(alert.vendor.rawValue):reset:\(name):\(expires)"
            title = "\(vendor) reset expires soon"
            var sentences: [String] = []
            if let expiresAt = reset.expiresAt {
                var gregorian = Calendar(identifier: .gregorian)
                gregorian.timeZone = calendar.timeZone
                let time = gregorian.dateComponents([.hour, .minute], from: expiresAt)
                let date = UsageText.date(expiresAt, now: now, calendar: calendar)
                sentences.append("\(name), \(date) at \(style.time(hour: time.hour ?? 0, minute: time.minute ?? 0)).")
            } else {
                sentences.append("\(name).")
            }
            if let readAt {
                sentences.append("Last read \(UsageText.date(readAt, now: now, calendar: calendar, style: style)).")
            }
            body = sentences.joined(separator: " ")
        }
    }

    /// A length of time in its two largest units: "3 days 20 hours", "1 hour 5 minutes" or "12 minutes".
    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = UsageText.minutes(in: seconds)
        let (days, hours) = (minutes / 1_440, minutes / 60 % 24)
        let parts =
            days > 0
            ? [(days, "day"), (hours, "hour")]
            : [(hours, "hour"), (minutes % 60, "minute")]
        return parts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }.joined(separator: " ")
    }
}
