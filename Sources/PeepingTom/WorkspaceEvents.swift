import AppKit
import PeepingTomCore

/// macOS's running apps, wake and clock notifications.
final class WorkspaceEvents: SystemEvents {
    private let workspace = NSWorkspace.shared
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private var apps: NSKeyValueObservation?

    var runningApps: [KeepAwakeApp] {
        var seen: Set<String> = []
        return workspace.runningApplications.compactMap { app in
            guard let identifier = app.bundleIdentifier, seen.insert(identifier).inserted else { return nil }
            return KeepAwakeApp(bundleIdentifier: identifier, name: app.localizedName ?? identifier)
        }
    }

    func start(onChange: @escaping @MainActor () -> Void) {
        stop()
        // The launch and quit notifications skip background and menu bar (LSUIElement) apps, which the list of
        // running apps includes, so it is observed too.
        apps = workspace.observe(\.runningApplications) { _, _ in
            Task { @MainActor in onChange() }
        }
        let center = workspace.notificationCenter
        let names: [(NotificationCenter, Notification.Name)] = [
            (center, NSWorkspace.didLaunchApplicationNotification),
            (center, NSWorkspace.didTerminateApplicationNotification),
            (center, NSWorkspace.didWakeNotification),
            (.default, .NSSystemClockDidChange),
            (.default, .NSSystemTimeZoneDidChange),
        ]
        observers = names.map { center, name in
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { onChange() }
            }
            return (center, token)
        }
    }

    func stop() {
        apps = nil
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
    }
}
