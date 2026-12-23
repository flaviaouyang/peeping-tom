import AppKit
import Observation
import PeepingTomCore

/// What the Choose an app page asks of macOS; tests and snapshots stand in for it.
@MainActor
protocol AppDirectory: AnyObject, Sendable {
    /// The bundle identifiers of the running apps that show in the Dock.
    var dockBundleIDs: Set<String> { get }

    /// Finds the installed apps. It reads the disk, so call it off the main thread.
    nonisolated func installedApps() -> [KeepAwakeApp]

    /// An app's own icon.
    ///
    /// - Parameter bundleIdentifier: What identifies the app.
    /// - Returns: The icon, or nil if there is none.
    func icon(for bundleIdentifier: String) -> NSImage?
}

/// The apps the user can choose from, and their icons.
@MainActor
@Observable
final class AppLibrary {
    /// The installed apps, as last found; nil before the first search.
    private(set) var installed: [KeepAwakeApp]?

    @ObservationIgnored private let directory: (any AppDirectory)?
    /// Icons already read, nil for an app without one.
    @ObservationIgnored private var icons: [String: NSImage?] = [:]

    /// Creates the library. Nothing is read until it is asked for.
    ///
    /// - Parameter directory: What finds apps and icons; nil finds none.
    init(directory: (any AppDirectory)?) {
        self.directory = directory
    }

    /// The bundle identifiers of the running apps that show in the Dock.
    var dockBundleIDs: Set<String> { directory?.dockBundleIDs ?? [] }

    /// Looks for installed apps again, off the main thread.
    func refresh() async {
        guard let directory else { return }
        let found = await Task.detached(priority: .userInitiated) { directory.installedApps() }.value
        icons = [:]
        if found != installed { installed = found }
    }

    /// An app's icon, read once.
    ///
    /// - Parameter app: The app.
    /// - Returns: The icon, or nil if there is none.
    func icon(for app: KeepAwakeApp) -> NSImage? {
        if let known = icons[app.bundleIdentifier] { return known }
        let icon = directory?.icon(for: app.bundleIdentifier)
        icons[app.bundleIdentifier] = .some(icon)
        return icon
    }
}

/// The apps in this Mac's applications folders.
final class SystemAppDirectory: AppDirectory {
    private let workspace = NSWorkspace.shared

    /// How deep to look for apps: in the folder itself and in the folders directly inside it, such as Utilities.
    nonisolated private static let maxDepth = 2

    var dockBundleIDs: Set<String> {
        Set(workspace.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
    }

    nonisolated func installedApps() -> [KeepAwakeApp] {
        let folders = ["/Applications", "/System/Applications"].map { URL(filePath: $0, directoryHint: .isDirectory) }
        let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications")
        // Peeping Tom is always open while it keeps the Mac awake, so choosing it would mean nothing.
        return Self.apps(in: folders + [home]).filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }
    }

    /// Finds the apps in some folders; a folder that isn't there has none.
    ///
    /// - Parameter folders: Where to look.
    /// - Returns: Every app that has a bundle identifier.
    nonisolated static func apps(in folders: [URL]) -> [KeepAwakeApp] {
        let files = FileManager.default
        return folders.flatMap { folder -> [KeepAwakeApp] in
            guard
                let items = files.enumerator(
                    at: folder, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { return [] }
            return items.compactMap { item in
                if items.level >= maxDepth { items.skipDescendants() }
                guard let url = item as? URL, url.pathExtension == "app",
                    let identifier = Bundle(url: url)?.bundleIdentifier
                else { return nil }
                let name = files.displayName(atPath: url.path)
                // The Finder's setting to show every extension adds it here.
                return KeepAwakeApp(
                    bundleIdentifier: identifier, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name)
            }
        }
    }

    func icon(for bundleIdentifier: String) -> NSImage? {
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            return workspace.icon(for: .applicationBundle)
        }
        return workspace.icon(forFile: url.path)
    }
}
