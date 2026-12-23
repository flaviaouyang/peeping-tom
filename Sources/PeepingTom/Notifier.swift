import Foundation
import PeepingTomCore
import UserNotifications

/// Sends notifications; tests stand in for the system's.
@MainActor
protocol Notifier: AnyObject {
    /// Asks the user to allow notifications; macOS shows its question only the first time.
    ///
    /// - Parameter completion: Gets whether they are allowed, once the user has answered.
    func requestPermission(then completion: @escaping @MainActor (Bool) -> Void)

    /// Shows a notification now.
    ///
    /// - Parameters:
    ///   - text: What it says.
    ///   - part: The part a click opens.
    ///   - completion: Gets whether macOS took it, which it doesn't without the user's permission.
    func post(
        _ text: any NotificationText, opening part: PartTab, then completion: @escaping @MainActor (Bool) -> Void)
}

/// The key of a notification's `userInfo` that names the part a click opens.
private let partKey = "part"

extension PartTab {
    /// What a notification carries so that a click opens this part.
    var userInfo: [String: String] { [partKey: rawValue] }

    /// The part a notification opens, or nil when it names none.
    ///
    /// - Parameter userInfo: The notification's `userInfo`.
    init?(userInfo: [AnyHashable: Any]) {
        guard let name = userInfo[partKey] as? String else { return nil }
        self.init(rawValue: name)
    }
}

/// macOS's notifications.
final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    private let center: UNUserNotificationCenter
    private let open: @MainActor (PartTab) -> Void

    /// Whether macOS takes notifications from this process: asking from outside an app bundle raises an exception.
    ///
    /// - Parameters:
    ///   - bundle: The main bundle's folder.
    ///   - identifier: Its identifier.
    /// - Returns: Whether it is an app.
    static func isAvailable(bundle: URL, identifier: String?) -> Bool {
        bundle.pathExtension == "app" && identifier != nil
    }

    /// Takes over the system's notifications, or gives nil outside an app bundle.
    ///
    /// - Parameter open: Opens the part whose notification was clicked.
    init?(open: @escaping @MainActor (PartTab) -> Void) {
        guard Self.isAvailable(bundle: Bundle.main.bundleURL, identifier: Bundle.main.bundleIdentifier) else {
            return nil
        }
        center = .current()
        self.open = open
        super.init()
        center.delegate = self
    }

    // The system calls these closures and methods off the main thread.

    func requestPermission(then completion: @escaping @MainActor (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { @Sendable isAllowed, error in
            if let error { NSLog("Peeping Tom couldn't ask to send notifications: %@", "\(error)") }
            Task { @MainActor in completion(isAllowed) }
        }
    }

    func post(
        _ text: any NotificationText, opening part: PartTab, then completion: @escaping @MainActor (Bool) -> Void
    ) {
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.userInfo = part.userInfo
        center.add(UNNotificationRequest(identifier: text.id, content: content, trigger: nil)) { @Sendable error in
            if let error { NSLog("Peeping Tom couldn't send a notification: %@", "\(error)") }
            let isSent = error == nil
            Task { @MainActor in completion(isSent) }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
            let part = PartTab(userInfo: response.notification.request.content.userInfo)
        {
            Task { @MainActor in open(part) }
        }
        completionHandler()
    }
}
