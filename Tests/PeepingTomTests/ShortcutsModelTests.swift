import Foundation
import PeepingTomCore
import Testing

@testable import PeepingTom

@MainActor
@Test func recordingExplainsRefusalsSavesAndCancels() {
    let suite = "com.example.shortcuts.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(loader: { [] }, defaults: defaults)
    model.screen = .shortcuts
    #expect(model.shortcutHint == .intro)

    model.recordingAction = .refresh
    #expect(model.shortcutHint == .recording(.refresh))
    let find = KeyCombo(.character("f"), .command)
    #expect(model.handle(find))
    #expect(model.shortcutHint == .refused(find, .taken(by: .search), recording: .refresh))
    let bare = KeyCombo(.character("r"))
    #expect(model.handle(bare))
    #expect(model.shortcutHint == .refused(bare, .needsModifier, recording: .refresh))
    #expect(model.recordingAction == .refresh)

    let new = KeyCombo(.character("r"), [.shift, .command])
    #expect(model.handle(new))
    #expect(model.shortcutHint == .saved(new, for: .refresh))
    #expect(model.recordingAction == nil)
    #expect(model.shortcuts.combo(for: .refresh) == new)
    #expect(AppModel(loader: { [] }, defaults: defaults).shortcuts.combo(for: .refresh) == new)

    model.recordingAction = .next
    #expect(model.handle(KeyCombo(.escape)))
    #expect(model.shortcutHint == .intro)
    #expect(model.screen == .shortcuts)
    #expect(model.shortcuts.combo(for: .next) == KeyCombo(.down))

    model.recordingAction = .quit
    model.restoreDefaultShortcuts()
    #expect(model.shortcutHint == .restored)
    #expect(model.shortcuts == .defaults)
    model.recordingAction = nil
    #expect(model.shortcutHint == .intro)
}

@MainActor
@Test func heldKeysRepeatOnlyToMoveThroughTheSchedule() {
    let suite = "com.example.shortcuts.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(loader: { [] }, defaults: defaults)
    model.show(DemoJobs.all, at: Date())

    // The press that records a shortcut, held: its repeats neither record again nor run the new action.
    let settings = KeyCombo(.character("k"), .command)
    model.recordingAction = .settings
    #expect(model.handle(settings))
    #expect(model.handle(settings, isRepeat: true))
    #expect(model.screen == .schedule)
    #expect(model.shortcutHint == .saved(settings, for: .settings))

    #expect(model.handle(KeyCombo(.down)))
    let first = model.keyboardRow
    #expect(first != nil)
    #expect(model.handle(KeyCombo(.down), isRepeat: true))
    #expect(model.keyboardRow != first)

    #expect(!model.handle(KeyCombo(.character("x")), isRepeat: true))
    #expect(model.handle(settings))
    #expect(model.screen == .settings)
}

@MainActor
@Test func savedBindingsThatCanNoLongerBeRecordedAreReset() throws {
    let suite = "com.example.shortcuts.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer { defaults.removePersistentDomain(forName: suite) }
    // ⌘V edits the search field, J alone types and a private-use character can't be pressed; ⌘K is fine.
    let saved = #"""
        {"bindings":["refresh",{"modifiers":8,"key":{"character":{"_0":"v"}}},
        "next",{"modifiers":0,"key":{"character":{"_0":"j"}}},
        "open",{"modifiers":8,"key":{"character":{"_0":"\uF704"}}},
        "search",{"modifiers":8,"key":{"character":{"_0":"k"}}}]}
        """#
    defaults.set(Data(saved.utf8), forKey: "shortcuts")
    let model = AppModel(loader: { [] }, defaults: defaults)
    for action in [ShortcutAction.refresh, .next, .open] {
        #expect(model.shortcuts.combo(for: action) == ShortcutMap.defaults.combo(for: action))
    }
    #expect(model.shortcuts.combo(for: .search) == KeyCombo(.character("k"), .command))
}
