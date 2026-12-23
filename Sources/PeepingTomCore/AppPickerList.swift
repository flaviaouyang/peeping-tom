import Foundation

/// The apps offered on the Choose an app page: the open ones, then the others, each in alphabetical order.
public struct AppPickerList: Equatable, Sendable {
    /// An app in the list.
    public struct Entry: Identifiable, Equatable, Sendable {
        /// The app.
        public let app: KeepAwakeApp
        /// Whether the user has already chosen it.
        public let isAdded: Bool

        public var id: String { app.bundleIdentifier }
    }

    /// The open apps that match the search.
    public let open: [Entry]
    /// The installed apps that match the search and aren't open.
    public let notOpen: [Entry]
    /// How many apps there are to search.
    public let total: Int

    /// Builds the list, with each bundle identifier once.
    ///
    /// macOS also reports its own background processes as running; one is listed only if it is installed or shows
    /// in the Dock.
    ///
    /// - Parameters:
    ///   - running: Every running app.
    ///   - dockBundleIDs: The bundle identifiers of the running apps that show in the Dock.
    ///   - installed: The apps in the applications folders.
    ///   - chosen: The apps the user has already chosen.
    ///   - query: What names must contain, whatever the case or accents; blank for every app.
    public init(
        running: [KeepAwakeApp], dockBundleIDs: Set<String>, installed: [KeepAwakeApp], chosen: [KeepAwakeApp],
        query: String = ""
    ) {
        let listable = dockBundleIDs.union(installed.map(\.bundleIdentifier))
        let added = Set(chosen.map(\.bundleIdentifier))
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen: Set<String> = []

        func entries(_ apps: [KeepAwakeApp]) -> [Entry] {
            apps.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
                .sorted {
                    switch $0.name.localizedStandardCompare($1.name) {
                    case .orderedAscending: true
                    case .orderedDescending: false
                    case .orderedSame: $0.bundleIdentifier < $1.bundleIdentifier
                    }
                }
                .map { Entry(app: $0, isAdded: added.contains($0.bundleIdentifier)) }
        }
        let open = running.filter {
            listable.contains($0.bundleIdentifier) && seen.insert($0.bundleIdentifier).inserted
        }
        let notOpen = installed.filter { seen.insert($0.bundleIdentifier).inserted }
        self.open = entries(open)
        self.notOpen = entries(notOpen)
        total = seen.count
    }
}
