import Foundation
import PeepingTomCore
import Testing

@testable import PeepingTom

@MainActor
@Suite struct HidingModelTests {
    private let jobs = [
        Job(label: "com.example.first", source: .userAgent, triggers: [.interval(seconds: 600)]),
        Job(label: "com.example.second", source: .userAgent, triggers: [.interval(seconds: 3_600)]),
        Job(label: "com.example.sync", source: .userAgent, triggers: [.watchPaths(["/tmp/x"])]),
    ]

    private func model(_ defaults: UserDefaults? = nil) -> AppModel {
        let defaults = defaults ?? UserDefaults(suiteName: "com.example.hiding-model.\(UUID())")!
        let model = AppModel(loader: { [] }, defaults: defaults)
        model.show(jobs, at: Date())
        return model
    }

    @Test func hidingAJobTakesItOffTheListAndUndoBringsItBack() {
        let model = model()
        model.selectedJob = jobs[0]
        model.hide(jobs[0])
        #expect(model.groups.ordered.map(\.id) == [jobs[1].id, jobs[2].id])
        #expect(model.selectedJob == nil)
        #expect(model.lastHidden?.text == "First hidden")
        #expect(model.hiddenList.hiddenCount == 1)
        model.undoHide()
        #expect(model.groups.count == 3)
        #expect(model.lastHidden == nil)
    }

    @Test func hidingASectionAndPuttingItBackKeepsSingleHides() {
        let model = model()
        model.hide(jobs[0])
        model.hide(JobSection.interval)
        #expect(model.groups.ordered.map(\.id) == [jobs[2].id])
        #expect(model.hiddenList.hiddenCount == 2)
        model.putBack(JobSection.interval)
        #expect(model.groups.ordered.map(\.id) == [jobs[1].id, jobs[2].id])
        #expect(model.isHidden(jobs[0]))
        #expect(model.lastHidden == nil)
    }

    @Test func hiddenThingsAreSavedAcrossLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "com.example.hiding-model.\(UUID())"))
        let first = model(defaults)
        first.hide(jobs[1])
        first.hide(JobSection.onEvents)
        let second = model(defaults)
        #expect(second.groups.ordered.map(\.id) == [jobs[0].id])
        #expect(second.lastHidden == nil)
    }

    @Test func theArrowKeysReachHiddenRowsOnlyWhileTheyShow() {
        let model = model()
        model.hide(jobs[2])
        #expect(model.rowOrder == [jobs[0].id, jobs[1].id])
        model.showsHidden = true
        #expect(model.rowOrder == [jobs[0].id, jobs[1].id, jobs[2].id])
        for _ in 0..<3 { model.perform(.next) }
        #expect(model.keyboardRow == jobs[2].id)
        model.perform(.open)
        #expect(model.selectedJob?.id == jobs[2].id)
        model.selectedJob = nil
        model.showsHidden = false
        #expect(model.keyboardRow == nil)
    }

    @Test func aSearchOnlyHiddenJobsMatchOffersThem() {
        let model = model()
        model.hide(jobs[2])
        model.searchText = "sync"
        #expect(model.scheduleContent == .noMatches(query: "sync", hidden: 1))
        model.showsHidden = true
        #expect(model.scheduleContent == .list)
        model.searchText = "nothing"
        #expect(model.scheduleContent == .noMatches(query: "nothing", hidden: 0))
    }

    @Test func withEverythingHiddenTheListIsItsLastLine() {
        let model = model()
        for section in JobSection.allCases { model.hide(section) }
        #expect(model.groups.count == 0)
        #expect(model.scheduleContent == .list)
        #expect(model.hiddenList.hiddenCount == 3)
    }

    @Test func theHiddenListClosesOnceItIsEmpty() {
        let model = model()
        model.hide(jobs[0])
        model.showsHidden = true
        model.putBack(jobs[0])
        #expect(!model.showsHidden)
        model.hide(JobSection.interval)
        model.showsHidden = true
        model.undoHide()
        #expect(!model.showsHidden)
    }

    @Test func closingThePopoverFoldsTheHiddenListAndDropsUndo() {
        let model = model()
        model.hide(jobs[0])
        model.showsHidden = true
        model.popoverDidClose()
        #expect(!model.showsHidden)
        #expect(model.lastHidden == nil)
        #expect(model.isHidden(jobs[0]))
    }
}
