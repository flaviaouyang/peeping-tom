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

    @Test func aScheduleOfHiddenJobsSaysSo() {
        #expect(
            ScheduleContent(hasLoaded: true, isRefreshing: false, visibleCount: 0, hiddenCount: 4, searchText: "")
                == .onlyHidden)
        #expect(
            ScheduleContent(hasLoaded: true, isRefreshing: false, visibleCount: 0, hiddenCount: 4, searchText: "x")
                == .noMatches(query: "x"))
    }

    @Test func jobsTheUserHidCountOnlyWhenNothingElseShows() {
        func content(_ visible: Int, hidden: Int, shows: Bool = false, search: String = "") -> ScheduleContent {
            ScheduleContent(
                hasLoaded: true, isRefreshing: false, visibleCount: visible, userHiddenCount: hidden,
                showsHidden: shows, searchText: search)
        }
        #expect(content(0, hidden: 3) == .list)
        #expect(content(0, hidden: 2, search: "x") == .noMatches(query: "x", hidden: 2))
        #expect(content(0, hidden: 2, shows: true, search: "x") == .list)
        #expect(content(0, hidden: 0, shows: true, search: "x") == .noMatches(query: "x"))
        #expect(content(1, hidden: 2, search: "x") == .list)
    }

    @Test func aSearchWithoutMatchesStaysPutWhileScanning() {
        #expect(
            ScheduleContent(hasLoaded: true, isRefreshing: true, visibleCount: 0, searchText: " billing ")
                == .noMatches(query: "billing"))
        #expect(ScheduleContent(hasLoaded: true, isRefreshing: true, visibleCount: 3, searchText: "") == .list)
    }
}
