import Foundation

/// What the schedule shows under the search field.
public enum ScheduleContent: Equatable, Sendable {
    /// The jobs, grouped, ending with the way to the hidden ones if there are any; with every job hidden, only
    /// that.
    case list
    /// A notice that jobs are being read: before the first scan, or during a refresh the user asked for with
    /// nothing to show. A background scan keeps what shows, so the notice never flickers.
    case loading
    /// A notice that no jobs were found, with a way to look again.
    case empty
    /// A notice that only Apple's jobs were found, which the filter hides, with a way to show them.
    case onlyHidden
    /// A notice that no listed job matches the search, with a way to clear it and, when jobs the user has
    /// hidden match, how many and a way to show them.
    case noMatches(query: String, hidden: Int = 0)

    /// Picks what to show.
    ///
    /// - Parameters:
    ///   - hasLoaded: Whether a scan has finished.
    ///   - isRefreshing: Whether a scan the user asked for is in progress.
    ///   - visibleCount: Jobs listed: those left after the filters that the user hasn't hidden.
    ///   - hiddenCount: Jobs the Apple filter hides.
    ///   - userHiddenCount: Jobs the user has hidden, among those left after the filters.
    ///   - showsHidden: Whether the Hidden list is open.
    ///   - searchText: The search field's text.
    public init(
        hasLoaded: Bool, isRefreshing: Bool, visibleCount: Int, hiddenCount: Int = 0, userHiddenCount: Int = 0,
        showsHidden: Bool = false, searchText: String
    ) {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !hasLoaded {
            self = .loading
        } else if visibleCount > 0 || (userHiddenCount > 0 && (query.isEmpty || showsHidden)) {
            // With everything hidden the list is only its last line, the way to the Hidden list.
            self = .list
        } else if !query.isEmpty {
            self = .noMatches(query: query, hidden: userHiddenCount)
        } else {
            self = isRefreshing ? .loading : hiddenCount > 0 ? .onlyHidden : .empty
        }
    }
}
