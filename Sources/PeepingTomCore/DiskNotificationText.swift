import Foundation

/// What a notification about the disk says.
public struct DiskNotificationText: NotificationText, Equatable {
    /// Identifies the alert, so a repeat replaces the earlier notification.
    public var id: String
    /// The bold first line.
    public var title: String
    /// The rest.
    public var body: String

    /// Words an alert.
    ///
    /// - Parameters:
    ///   - alert: The alert.
    ///   - limits: The limits it was judged by.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read.
    public init(_ alert: DiskAlert, limits: DiskLimits = .standard, calendar: Calendar, style: ClockStyle) {
        id = alert.key
        let amount = DiskText.size(alert.bytes)
        switch alert.subject {
        case .program(let name):
            title = "\(name) is writing a lot"
            let when =
                alert.since.map { "since about \(DiskText.time($0, calendar: calendar, style: style))" }
                ?? "in the last hour"
            var sentences = ["\(amount) \(when)."]
            if let cause = alert.cause {
                sentences.append(
                    alert.isExplained
                        ? "\(cause.reason)." : "Likely cause of up to \(DiskText.size(cause.size)): \(cause.reason).")
            }
            body = sentences.joined(separator: " ")
        case .diskHour:
            title = "Heavy disk writes this hour"
            body = "\(amount) in the last hour, over the \(DiskText.limit(.diskHour, of: limits)) alert."
        case .diskDay:
            title = "Heavy disk writes today"
            body = "\(amount) in the last 24 hours, over the \(DiskText.limit(.diskDay, of: limits)) alert."
        }
    }
}
