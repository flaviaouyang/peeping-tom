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
        #expect(
            ShortcutProblem.taken(by: .search).message(for: KeyCombo(.character("f"), .command)).hasPrefix(
                "⌘F is already Search jobs."))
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
