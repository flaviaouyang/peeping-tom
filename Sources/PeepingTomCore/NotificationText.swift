/// What a notification says.
public protocol NotificationText: Sendable {
    /// Identifies the alert, so a repeat replaces the earlier notification.
    var id: String { get }
    /// The bold first line.
    var title: String { get }
    /// The rest.
    var body: String { get }
}
