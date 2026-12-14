import Foundation
import PeepingTomCore
import Testing

@testable import PeepingTom

@MainActor
@Suite struct ScheduleFocusTests {
    private let jobs = [
        Job(label: "com.example.first", source: .userAgent, triggers: [.interval(seconds: 600)]),
        Job(label: "com.example.second", source: .userAgent, triggers: [.interval(seconds: 3_600)]),
    ]

    private func model() -> AppModel {
        let model = AppModel(loader: { [] }, defaults: UserDefaults(suiteName: "com.example.focus.\(UUID())")!)
        model.show(jobs, at: Date())
        return model
    }

    @Test func escClearsTheKeyboardRowBeforeClosing() {
        let model = model()
        var closed = 0
        model.closePopover = { closed += 1 }
        model.perform(.next)
        #expect(model.keyboardRow == jobs[0].id)
        model.perform(.back)
        #expect(model.keyboardRow == nil)
        #expect(closed == 0)
        model.perform(.back)
        #expect(closed == 1)
    }

    @Test func everyArrowPressCountsEvenAtTheEnd() {
        let model = model()
        model.perform(.previous)
        model.perform(.next)
        model.perform(.next)
        #expect(model.keyboardRow == jobs[1].id)
        #expect(model.keyboardMoves == 3)
    }

    @Test func aRefreshForgetsARowThatIsGone() {
        let model = model()
        model.perform(.next)
        model.show([jobs[1]], at: Date())
        #expect(model.keyboardRow == nil)
    }
}
