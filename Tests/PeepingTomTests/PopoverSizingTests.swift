import Foundation
import Testing
@testable import PeepingTom

@MainActor
@Test func rememberedSize() {
    let suite = "com.example.resize.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(PopoverSizing.saved(in: defaults) == CGSize(width: 360, height: 540))
    defaults.set("large", forKey: "popoverSize")
    let model = AppModel(loader: { [] }, defaults: defaults)
    #expect(model.popoverSize == CGSize(width: 420, height: 720))
    model.popoverSize = CGSize(width: 497, height: 811)
    model.savePopoverSize()
    let reopened = AppModel(loader: { [] }, defaults: defaults)
    #expect(reopened.popoverSize == model.popoverSize)
    reopened.preparePopover(anchor: 600, screen: CGRect(x: 0, y: 0, width: 900, height: 700))
    #expect(reopened.popoverSize.height == 668)
    reopened.preparePopover(anchor: 600, screen: CGRect(x: 0, y: 0, width: 1440, height: 900))
    #expect(reopened.popoverSize == model.popoverSize)
}

@Test func cornerDrag() {
    let screen = CGRect(x: -1000, y: 0, width: 1000, height: 900)
    let centered = PopoverSizing(anchor: -500, screen: screen)
    let edge = PopoverSizing(anchor: -50, screen: screen)
    let start = PopoverSizing.initial
    #expect(centered.resized(start, by: CGSize(width: 30, height: -50)) == CGSize(width: 420, height: 590))
    #expect(edge.resized(start, by: CGSize(width: -30, height: 50)) == CGSize(width: 390, height: 490))
    #expect(edge.resized(start, by: CGSize(width: 900, height: 500)) == CGSize(width: 360, height: 440))
    #expect(edge.resized(start, by: CGSize(width: -900, height: -500)) == CGSize(width: 968, height: 868))
}

@Test func savedSizeFallsBack() {
    let suite = "com.example.resize.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    for bad: [Double] in [[500], [0, 600], [.nan, 600], [500, 600, 700]] {
        defaults.set(bad, forKey: "popoverSize")
        #expect(PopoverSizing.saved(in: defaults) == PopoverSizing.initial)
    }
    defaults.set("small", forKey: "popoverSize")
    #expect(PopoverSizing.saved(in: defaults) == PopoverSizing.minimum)
    defaults.set("medium", forKey: "popoverSize")
    #expect(PopoverSizing.saved(in: defaults) == PopoverSizing.initial)
}

@Test func fitWithoutOrOnSmallScreens() {
    let unknown = PopoverSizing()
    #expect(unknown.fit(CGSize(width: 500.4, height: 700)) == CGSize(width: 500, height: 700))
    #expect(unknown.resized(PopoverSizing.initial, by: CGSize(width: 40, height: -40)).height == 580)
    let narrow = PopoverSizing(anchor: 150, screen: CGRect(x: 0, y: 0, width: 300, height: 400))
    #expect(narrow.fit(CGSize(width: 900, height: 900)) == PopoverSizing.minimum)
}
