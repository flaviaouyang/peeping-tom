import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct HidingTests {
    private let now = date(2026, 12, 12, 8, 52)
    private let report = Job(
        label: "com.example.report", source: .userAgent,
        triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [9]))])
    private let fetch = Job(label: "com.example.fetch", source: .userAgent, triggers: [.interval(seconds: 600)])
    private let slow = Job(label: "com.example.slow", source: .userAgent, triggers: [.interval(seconds: 3_600)])
    private let watch = Job(label: "com.example.watch", source: .userAgent, triggers: [.watchPaths(["/tmp/x"])])

    private var groups: JobGroups { JobGroups(jobs: [report, fetch, slow, watch], now: now, calendar: toronto) }

    @Test func nothingHiddenListsEverything() {
        let split = ScheduleSplit(groups: groups, hidden: HiddenItems())
        #expect(split.shown.count == 4)
        #expect(split.hiddenCount == 0)
        #expect(!split.hasHidden)
    }

    @Test func aHiddenJobLeavesTheListAndKeepsItsSection() {
        let split = ScheduleSplit(groups: groups, hidden: HiddenItems(jobs: [fetch.id]))
        #expect(split.shown.interval.map(\.label) == ["com.example.slow"])
        #expect(split.hiddenJobs.interval.map(\.label) == ["com.example.fetch"])
        #expect(split.hiddenJobs.count == 1)
        #expect(split.hiddenCount == 1)
        #expect(split.hiddenSections.isEmpty)
    }

    @Test func aHiddenSectionHidesTheJobsNowInIt() {
        let split = ScheduleSplit(groups: groups, hidden: HiddenItems(sections: [.interval]))
        #expect(split.shown.ordered.map(\.label) == ["com.example.report", "com.example.watch"])
        #expect(split.hiddenSections == [HiddenSection(section: .interval, jobCount: 2)])
        #expect(split.hiddenJobs.count == 0)
        #expect(split.hiddenCount == 2)
    }

    @Test func aJobHiddenBothWaysCountsOnce() {
        let hidden = HiddenItems(jobs: [fetch.id], sections: [.interval, .onEvents])
        let split = ScheduleSplit(groups: groups, hidden: hidden)
        #expect(split.hiddenCount == 3)
        #expect(split.hiddenSections.map(\.section) == [.interval, .onEvents])
        #expect(split.hiddenJobs.ordered.map(\.label) == ["com.example.fetch"])
    }

    @Test func aJobThatLeavesAHiddenSectionShowsAgain() {
        var moved = fetch
        moved.triggers = [.watchPaths(["/tmp/y"])]
        let groups = JobGroups(jobs: [moved, slow], now: now, calendar: toronto)
        let split = ScheduleSplit(groups: groups, hidden: HiddenItems(sections: [.interval]))
        #expect(split.shown.ordered.map(\.label) == ["com.example.fetch"])
    }

    @Test func anEmptyHiddenSectionIsListedOnlyOutsideASearch() {
        let hidden = HiddenItems(sections: [.later])
        let listed = ScheduleSplit(groups: groups, hidden: hidden)
        #expect(listed.hiddenSections == [HiddenSection(section: .later, jobCount: 0)])
        #expect(listed.hasHidden)
        #expect(listed.hiddenCount == 0)
        let searched = ScheduleSplit(groups: groups, hidden: hidden, listsEmptySections: false)
        #expect(!searched.hasHidden)
    }

    @Test func everySectionHasItsJobs() {
        let groups = groups
        #expect(JobSection.allCases.flatMap { groups.jobs(in: $0) } == groups.ordered)
    }

    @Test func hiddenItemsSurviveSavingAndSkipUnknownSections() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.example.hiding.\(UUID())"))
        HiddenItems(jobs: [fetch.id, watch.id], sections: [.off]).save(to: defaults)
        #expect(HiddenItems(defaults: defaults) == HiddenItems(jobs: [fetch.id, watch.id], sections: [.off]))
        defaults.set(["off", "someday"], forKey: "hiddenSections")
        #expect(HiddenItems(defaults: defaults).sections == [.off])
    }
}
