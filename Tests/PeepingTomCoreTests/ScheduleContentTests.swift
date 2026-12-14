import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ScheduleContentTests {
    @Test func loadingShowsUntilTheFirstScanEnds() {
        #expect(ScheduleContent(hasLoaded: false, isLoading: true, visibleCount: 0, searchText: "") == .loading)
        #expect(ScheduleContent(hasLoaded: false, isLoading: false, visibleCount: 0, searchText: "x") == .loading)
    }

    @Test func anEmptyScheduleShowsLoadingWhileScanningAgain() {
        #expect(ScheduleContent(hasLoaded: true, isLoading: false, visibleCount: 0, searchText: " ") == .empty)
        #expect(ScheduleContent(hasLoaded: true, isLoading: true, visibleCount: 0, searchText: "") == .loading)
    }

    @Test func aSearchWithoutMatchesStaysPutWhileScanning() {
        #expect(
            ScheduleContent(hasLoaded: true, isLoading: true, visibleCount: 0, searchText: " billing ")
                == .noMatches(query: "billing"))
        #expect(ScheduleContent(hasLoaded: true, isLoading: true, visibleCount: 3, searchText: "") == .list)
    }
}
