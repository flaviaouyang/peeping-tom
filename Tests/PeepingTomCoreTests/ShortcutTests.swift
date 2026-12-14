import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ShortcutTests {
    @Test func defaultsReadAsTheDesignShowsThem() {
        let shown = ShortcutAction.allCases.map { ShortcutMap.defaults.combo(for: $0).display }
        #expect(shown == ["⌘F", "⌘R", "↑", "↓", "Return", "⌘,", "Esc", "⌘Q"])
    }

    @Test func modifiersFollowMacOSOrderAndCharactersIgnoreCase() {
        let combo = KeyCombo(.character("F"), [.command, .shift, .control, .option])
        #expect(combo.display == "⌃⌥⇧⌘F")
        #expect(combo == KeyCombo(.character("f"), [.option, .command, .shift, .control]))
    }

    @Test func keysWithoutCharactersReadAsMacOSWritesThem() {
        let keys: [KeyCombo.Key] = [.function(5), .home, .end, .pageUp, .pageDown, .forwardDelete]
        #expect(keys.map { KeyCombo($0, .shift).display } == ["⇧F5", "⇧↖", "⇧↘", "⇧⇞", "⇧⇟", "⇧⌦"])
        #expect(KeyCombo(.function(12)).isUsable && KeyCombo(.pageDown).isUsable)
        #expect(!KeyCombo(.forwardDelete).isUsable && KeyCombo(.forwardDelete, .control).isUsable)
    }

    @Test func bindingsSavedBeforeNewKeysStillDecode() throws {
        let saved = Data(
            #"{"bindings":["search",{"modifiers":8,"key":{"character":{"_0":"k"}}},"back",{"modifiers":4,"key":{"escape":{}}}]}"#
                .utf8)
        let map = try JSONDecoder().decode(ShortcutMap.self, from: saved)
        #expect(map.combo(for: .search) == KeyCombo(.character("k"), .command))
        #expect(map.combo(for: .back) == KeyCombo(.escape, .shift))
    }

    @Test func savedBindingsRecordingCouldNotKeepFallBackToDefaults() throws {
        let saved = Data(
            #"""
            {"bindings":["search",{"modifiers":12,"key":{"character":{"_0":"!"}}},
            "refresh",{"modifiers":8,"key":{"character":{"_0":"v"}}},
            "next",{"modifiers":0,"key":{"character":{"_0":"j"}}},
            "open",{"modifiers":8,"key":{"character":{"_0":""}}},
            "quit",{"modifiers":12,"key":{"character":{"_0":"1"}}}]}
            """#.utf8)
        let typable = Set("abcdefghijklmnopqrstuvwxyz0123456789,".map(String.init))
        let map = try JSONDecoder().decode(ShortcutMap.self, from: saved).keepingRecordable { typable.contains($0) }
        for action in [ShortcutAction.search, .refresh, .next, .open] {
            #expect(map.combo(for: action) == ShortcutMap.defaults.combo(for: action))
        }
        #expect(map.combo(for: .quit) == KeyCombo(.character("1"), [.shift, .command]))
    }

    @Test func assigningMovesTheBindingAndFindsTheAction() throws {
        var map = ShortcutMap.defaults
        try map.assign(KeyCombo(.character("l"), .command), to: .refresh)
        #expect(map.combo(for: .refresh).display == "⌘L")
        #expect(map.action(for: KeyCombo(.character("l"), .command)) == .refresh)
        #expect(map.action(for: KeyCombo(.character("r"), .command)) == nil)
    }

    @Test func conflictsAndBareTypingKeysAreRefused() {
        var map = ShortcutMap.defaults
        #expect(throws: ShortcutProblem.taken(by: .search)) {
            try map.assign(KeyCombo(.character("f"), .command), to: .refresh)
        }
        #expect(throws: ShortcutProblem.needsModifier) { try map.assign(KeyCombo(.character("j")), to: .next) }
        #expect(throws: ShortcutProblem.needsModifier) { try map.assign(KeyCombo(.space, .shift), to: .open) }
        #expect(throws: ShortcutProblem.needsModifier) { try map.assign(KeyCombo(.tab), to: .next) }
        #expect(throws: ShortcutProblem.needsModifier) {
            try map.assign(KeyCombo(.character("e"), .option), to: .search)
        }
        #expect(map == .defaults)
    }

    @Test func combinationsTheSearchFieldUsesAreRefused() {
        var map = ShortcutMap.defaults
        let editing =
            [
                KeyCombo(.left), KeyCombo(.right, .shift), KeyCombo(.left, .option), KeyCombo(.right, .command),
                KeyCombo(.character("a"), .command), KeyCombo(.character("c"), .command),
                KeyCombo(.character("v"), .command), KeyCombo(.character("x"), .command),
                KeyCombo(.character("z"), [.shift, .command]), KeyCombo(.delete, .command),
            ] + "aekfbdhnp".map { KeyCombo(.character(String($0)), .control) } + [
                KeyCombo(.character("e"), [.shift, .control])
            ]
        for combo in editing {
            #expect(throws: ShortcutProblem.editsSearchField) { try map.assign(combo, to: .refresh) }
        }
        try? map.assign(KeyCombo(.left, .control), to: .previous)
        try? map.assign(KeyCombo(.character("v"), [.option, .command]), to: .refresh)
        try? map.assign(KeyCombo(.character("j"), .control), to: .next)
        #expect(map.combo(for: .next) == KeyCombo(.character("j"), .control))
        #expect(map.combo(for: .previous) == KeyCombo(.left, .control))
        #expect(map.combo(for: .refresh) == KeyCombo(.character("v"), [.option, .command]))
        #expect(
            ShortcutHint.refused(KeyCombo(.character("v"), .command), .editsSearchField, recording: .refresh).lines
                == [
                    [.key(KeyCombo(.character("v"), .command)), .text(" would edit the search field.")],
                    [.text("Try another shortcut or press "), .key(KeyCombo(.escape)), .text(" to cancel.")],
                ])
        #expect(
            ShortcutHint.refused(KeyCombo(.left), .editsSearchField, recording: .previous).spoken.hasPrefix(
                "Left arrow would move the cursor in the search field."))
    }

    @Test func onlyArrowsReturnAndEscWorkWithoutCommandOrControl() {
        for key in [KeyCombo.Key.up, .down, .left, .right, .returnKey, .escape] {
            #expect(KeyCombo(key).isUsable)
        }
        for key in [KeyCombo.Key.character("r"), .space, .tab, .delete] {
            #expect(!KeyCombo(key, [.option, .shift]).isUsable)
            #expect(KeyCombo(key, .control).isUsable)
        }
    }

    @Test func hintsUseTheApprovedWordingWithKeycaps() {
        let refresh = KeyCombo(.character("r"), [.shift, .command])
        #expect(
            ShortcutHint.intro.spoken
                == "Choose an action to change its shortcut. Shortcuts work while Peeping Tom is active.")
        #expect(
            ShortcutHint.recording(.refresh).lines == [
                [.text("Press new keys for Refresh.")],
                [.text("Press "), .key(KeyCombo(.escape)), .text(" to cancel.")],
            ])
        #expect(
            ShortcutHint.refused(KeyCombo(.character("f"), .command), .taken(by: .search), recording: .refresh).lines
                == [
                    [.key(KeyCombo(.character("f"), .command)), .text(" is assigned to Search jobs.")],
                    [.text("Try another shortcut or press "), .key(KeyCombo(.escape)), .text(" to cancel.")],
                ])
        #expect(
            ShortcutHint.refused(KeyCombo(.character("r")), .needsModifier, recording: .refresh).lines == [
                [.key(KeyCombo(.character("r"))), .text(" alone would type in the search field.")],
                [
                    .text("Add "), .modifiers(.command), .text(" or "), .modifiers(.control), .text(", or press "),
                    .key(KeyCombo(.escape)),
                    .text(" to cancel."),
                ],
            ])
        #expect(
            ShortcutHint.refused(KeyCombo(.tab), .needsModifier, recording: .next).spoken.hasPrefix(
                "Tab alone would move focus."))
        #expect(
            ShortcutHint.refused(KeyCombo(.space, [.option, .shift]), .needsModifier, recording: .open).lines.first
                == [.key(KeyCombo(.space, [.option, .shift])), .text(" would type in the search field.")])
        #expect(ShortcutHint.saved(refresh, for: .refresh).lines == [[.text("Refresh now uses "), .key(refresh)]])
        #expect(ShortcutHint.restored.spoken == "Default shortcuts restored.")
    }

    @Test func voiceOverHearsEveryKeySpelledOut() {
        #expect(
            KeyCombo(.character(","), [.control, .option, .shift, .command]).spoken
                == "Control Option Shift Command Comma")
        #expect(KeyCombo(.up).spoken == "Up arrow")
        #expect(KeyCombo(.delete, .command).spoken == "Command Delete")
        #expect(ShortcutHint.recording(.refresh).spoken == "Press new keys for Refresh. Press Escape to cancel.")
        #expect(
            ShortcutHint.refused(KeyCombo(.character("r")), .needsModifier, recording: .refresh).spoken
                == "R alone would type in the search field. Add Command or Control, or press Escape to cancel.")
        #expect(
            ShortcutHint.saved(KeyCombo(.character("r"), [.shift, .command]), for: .refresh).spoken
                == "Refresh now uses Shift Command R")
    }

    @Test func compactHintsShortenOnlyTheFirstLine() {
        let long = KeyCombo(.returnKey, [.control, .option, .shift, .command])
        let taken = ShortcutHint.refused(long, .taken(by: .open), recording: .refresh)
        #expect(taken.compactLines == [[.key(long), .text(" is in use.")], taken.lines[1]])
        let bare = ShortcutHint.refused(KeyCombo(.space, [.option, .shift]), .needsModifier, recording: .open)
        #expect(bare.compactLines[0] == [.key(KeyCombo(.space, [.option, .shift])), .text(" can't be a shortcut.")])
        #expect(ShortcutHint.saved(long, for: .open).compactLines == [[.text("Now uses "), .key(long)]])
        #expect(ShortcutHint.recording(.open).compactLines == ShortcutHint.recording(.open).lines)
    }

    @Test func hintsKnowWhatIsBeingRecordedAndWhatWentWrong() {
        let refused = ShortcutHint.refused(KeyCombo(.character("r")), .needsModifier, recording: .refresh)
        #expect(refused.recordingAction == .refresh && refused.isProblem)
        #expect(ShortcutHint.recording(.open).recordingAction == .open)
        #expect(!ShortcutHint.recording(.open).isProblem)
        for hint in [ShortcutHint.intro, .saved(KeyCombo(.up), for: .next), .restored] {
            #expect(hint.recordingAction == nil && !hint.isProblem)
        }
    }

    @Test func onlyMovingThroughTheScheduleRepeatsWhileHeld() {
        #expect(ShortcutAction.allCases.filter(\.repeatsWhileHeld) == [.previous, .next])
    }

    @Test func reassigningAnActionItsOwnComboIsFine() throws {
        var map = ShortcutMap.defaults
        try map.assign(KeyCombo(.escape), to: .back)
        #expect(map == .defaults)
    }

    @Test func survivesAPropertyListRoundTrip() throws {
        var map = ShortcutMap.defaults
        try map.assign(KeyCombo(.character("k"), [.command, .shift]), to: .search)
        let data = try JSONEncoder().encode(map)
        #expect(try JSONDecoder().decode(ShortcutMap.self, from: data) == map)
    }
}
