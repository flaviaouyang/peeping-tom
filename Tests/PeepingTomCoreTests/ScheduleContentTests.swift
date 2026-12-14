import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ScheduleContentTests {
    @Test func loadingShowsUntilTheFirstScanEnds() {
        #expect(ScheduleContent(hasLoaded: false, isRefreshing: true, visibleCount: 0, searchText: "") == .loading)
        #expect(ScheduleContent(hasLoaded: false, isRefreshing: false, visibleCount: 0, searchText: "x") == .loading)
    }

    @Test func anEmptyScheduleShowsLoadingOnlyForARefreshAsked() {
        #expect(ScheduleContent(hasLoaded: true, isRefreshing: false, visibleCount: 0, searchText: " ") == .empty)
        #expect(ScheduleContent(hasLoaded: true, isRefreshing: true, visibleCount: 0, searchText: "") == .loading)
    }

    @Test func aSearchWithoutMatchesStaysPutWhileScanning() {
        #expect(
            ScheduleContent(hasLoaded: true, isRefreshing: true, visibleCount: 0, searchText: " billing ")
                == .noMatches(query: "billing"))
        #expect(ScheduleContent(hasLoaded: true, isRefreshing: true, visibleCount: 3, searchText: "") == .list)
    }
}
