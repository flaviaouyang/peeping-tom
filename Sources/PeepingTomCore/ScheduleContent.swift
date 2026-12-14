import Foundation

/// What the schedule shows under the search field.
public enum ScheduleContent: Equatable, Sendable {
    /// The jobs, grouped.
    case list
    /// A notice that jobs are being read: before the first scan, or during one with nothing to show.
    case loading
    /// A notice that no jobs were found, with a way to look again.
    case empty
    /// A notice that no job matches the search, with a way to clear it.
    case noMatches(query: String)

    /// Picks what to show.
    ///
    /// - Parameters:
    ///   - hasLoaded: Whether a scan has finished.
    ///   - isLoading: Whether a scan is in progress.
    ///   - visibleCount: Jobs left after the filters.
    ///   - searchText: The search field's text.
    public init(hasLoaded: Bool, isLoading: Bool, visibleCount: Int, searchText: String) {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !hasLoaded {
            self = .loading
        } else if visibleCount > 0 {
            self = .list
        } else if !query.isEmpty {
            self = .noMatches(query: query)
        } else {
            self = isLoading ? .loading : .empty
        }
    }
}
