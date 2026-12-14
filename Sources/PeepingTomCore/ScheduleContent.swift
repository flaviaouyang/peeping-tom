import Foundation

/// What the schedule shows under the search field.
public enum ScheduleContent: Equatable, Sendable {
    /// The jobs, grouped.
    case list
    /// A notice that jobs are being read: before the first scan, or during a refresh the user asked for with
    /// nothing to show. A background scan keeps what shows, so the notice never flickers.
    case loading
    /// A notice that no jobs were found, with a way to look again.
    case empty
    /// A notice that only Apple's jobs were found, which the filter hides, with a way to show them.
    case onlyHidden
    /// A notice that no job matches the search, with a way to clear it.
    case noMatches(query: String)

    /// Picks what to show.
    ///
    /// - Parameters:
    ///   - hasLoaded: Whether a scan has finished.
    ///   - isRefreshing: Whether a scan the user asked for is in progress.
    ///   - visibleCount: Jobs left after the filters.
    ///   - hiddenCount: Jobs the Apple filter hides.
    ///   - searchText: The search field's text.
    public init(hasLoaded: Bool, isRefreshing: Bool, visibleCount: Int, hiddenCount: Int = 0, searchText: String) {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !hasLoaded {
            self = .loading
        } else if visibleCount > 0 {
            self = .list
        } else if !query.isEmpty {
            self = .noMatches(query: query)
        } else {
            self = isRefreshing ? .loading : hiddenCount > 0 ? .onlyHidden : .empty
        }
    }
}
