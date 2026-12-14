import Foundation

/// Something the popover does from the keyboard. App-local: these work only while Peeping Tom is active.
public enum ShortcutAction: String, CaseIterable, Codable, Sendable {
    case search, refresh, previous, next, open, settings, back, quit

    /// The action's name in the shortcut list.
    public var title: String {
        switch self {
        case .search: "Search jobs"
        case .refresh: "Refresh"
        case .previous: "Previous job"
        case .next: "Next job"
        case .open: "Open selected job"
        case .settings: "Settings"
        case .back: "Back or close"
        case .quit: "Quit Peeping Tom"
        }
    }

    /// Whether holding its keys runs it again and again: only moving through the schedule does. Any other action
    /// runs once per press, so keys just recorded can't fire as they are held.
    public var repeatsWhileHeld: Bool { self == .previous || self == .next }
}

/// A key with its modifiers, such as ⌘R or ↑.
public struct KeyCombo: Hashable, Codable, Sendable {
    /// A key, named when it has no character of its own.
    public enum Key: Hashable, Codable, Sendable {
        /// A key that types a character; stored lower case.
        case character(String)
        /// An arrow key.
        case up, down, left, right
        /// Return, Escape, Tab, the space bar and Delete.
        case returnKey, escape, tab, space, delete
        /// Forward delete (⌦), Home, End, Page Up and Page Down.
        case forwardDelete, home, end, pageUp, pageDown
        /// A function key, F1 to F20.
        case function(Int)

        /// How macOS writes the key alone: "R", "↑", "Return", "⌫".
        public var display: String {
            switch self {
            case .character(let text): text.uppercased()
            case .up: "↑"
            case .down: "↓"
            case .left: "←"
            case .right: "→"
            case .returnKey: "Return"
            case .escape: "Esc"
            case .tab: "Tab"
            case .space: "Space"
            case .delete: "⌫"
            case .forwardDelete: "⌦"
            case .home: "↖"
            case .end: "↘"
            case .pageUp: "⇞"
            case .pageDown: "⇟"
            case .function(let number): "F\(number)"
            }
        }

        /// The key's name spoken: "R", "Comma", "Up arrow", "Delete".
        public var spoken: String {
            switch self {
            case .character(let text): Self.punctuationNames[text] ?? text.uppercased()
            case .up: "Up arrow"
            case .down: "Down arrow"
            case .left: "Left arrow"
            case .right: "Right arrow"
            case .returnKey: "Return"
            case .escape: "Escape"
            case .tab: "Tab"
            case .space: "Space"
            case .delete: "Delete"
            case .forwardDelete: "Forward delete"
            case .home: "Home"
            case .end: "End"
            case .pageUp: "Page up"
            case .pageDown: "Page down"
            case .function(let number): "F\(number)"
            }
        }

        /// Names for punctuation keys, which speech may otherwise skip.
        private static let punctuationNames = [
            ",": "Comma", ".": "Period", "/": "Slash", "\\": "Backslash", ";": "Semicolon", "'": "Quote",
            "[": "Left bracket", "]": "Right bracket", "-": "Minus", "=": "Equals", "`": "Grave accent",
        ]
    }

    /// Modifier keys, in the order macOS writes them: ⌃ ⌥ ⇧ ⌘.
    public struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        /// The set as bits.
        public let rawValue: Int

        /// Creates a set from its bits.
        ///
        /// - Parameter rawValue: The bits.
        public init(rawValue: Int) { self.rawValue = rawValue }

        /// Control (⌃).
        public static let control = Modifiers(rawValue: 1)
        /// Option (⌥).
        public static let option = Modifiers(rawValue: 2)
        /// Shift (⇧).
        public static let shift = Modifiers(rawValue: 4)
        /// Command (⌘).
        public static let command = Modifiers(rawValue: 8)

        /// Each modifier's mark and name, in the order macOS writes them.
        private static let names: [(modifier: Modifiers, mark: String, name: String)] = [
            (.control, "⌃", "Control"), (.option, "⌥", "Option"), (.shift, "⇧", "Shift"), (.command, "⌘", "Command"),
        ]

        /// The marks as macOS writes them: "⌃⌥⇧⌘".
        public var display: String { Self.names.filter { contains($0.modifier) }.map(\.mark).joined() }

        /// The modifiers' names, in the same order: ["Control", "Command"].
        public var spokenNames: [String] { Self.names.filter { contains($0.modifier) }.map(\.name) }
    }

    /// The key pressed.
    public var key: Key
    /// The modifiers held with it.
    public var modifiers: Modifiers

    /// Creates a combination.
    ///
    /// - Parameters:
    ///   - key: The key; a character is lower-cased.
    ///   - modifiers: Held modifiers.
    public init(_ key: Key, _ modifiers: Modifiers = []) {
        if case .character(let text) = key {
            self.key = .character(text.lowercased())
        } else {
            self.key = key
        }
        self.modifiers = modifiers
    }

    /// How macOS writes it: "⌘R", "⌥⇧F", "↑", "Return", "Esc".
    public var display: String { modifiers.display + key.display }

    /// How VoiceOver should say it, every key spelled out: "Command Shift R", "Up arrow", "Escape".
    public var spoken: String { (modifiers.spokenNames + [key.spoken]).joined(separator: " ") }

    /// Keys that move or edit in a text field with ⌃, as Cocoa binds them: start and end of line, kill, forward,
    /// back, delete, backspace, next and previous line.
    private static let textFieldControlKeys: Set<String> = ["a", "e", "k", "f", "b", "d", "h", "n", "p"]

    /// Whether the search field uses it to move the cursor or edit: ← and → without ⌃, ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z,
    /// ⌃A, ⌃E, ⌃K, ⌃F, ⌃B, ⌃D, ⌃H, ⌃N and ⌃P (each with or without ⇧), and ⌘ with either Delete.
    public var editsSearchField: Bool {
        switch key {
        case .left, .right: !modifiers.contains(.control)
        case .character(let text):
            switch modifiers.subtracting(.shift) {
            case .command: ["a", "c", "v", "x", "z"].contains(text)
            case .control: Self.textFieldControlKeys.contains(text)
            default: false
            }
        case .delete, .forwardDelete: modifiers.contains(.command)
        default: false
        }
    }

    /// Whether it can be a shortcut. A typing key, Tab or either Delete needs ⌘ or ⌃: alone it would type in the search
    /// field or take keyboard focus, and with only ⌥ it would take the dead keys that type accents.
    public var isUsable: Bool {
        switch key {
        case .character, .space, .delete, .forwardDelete, .tab: !modifiers.isDisjoint(with: [.command, .control])
        default: true
        }
    }

    /// Whether recording could keep it today: usable, not one the search field uses, and for a character one the
    /// keyboard types without modifiers, as key presses are now read (a binding saved as ⇧⌘! can't match).
    ///
    /// - Parameter isTypable: Whether the keyboard types a lower-case character without modifiers.
    /// - Returns: Whether a press can still make it and it would be kept.
    public func isRecordable(isTypable: (String) -> Bool) -> Bool {
        guard isUsable, !editsSearchField else { return false }
        guard case .character(let text) = key else { return true }
        return !text.unicodeScalars.contains { (0xF700...0xF8FF).contains($0.value) } && isTypable(text)
    }
}

/// Why a combination can't be assigned.
public enum ShortcutProblem: Error, Equatable, Sendable {
    /// Another action already uses it.
    case taken(by: ShortcutAction)
    /// A typing key, Tab or Delete without ⌘ or ⌃.
    case needsModifier
    /// The search field uses it to move the cursor or edit its text.
    case editsSearchField
}

/// A run of the shortcuts page's hint: words, or keys drawn as a keycap.
public enum HintPiece: Equatable, Sendable {
    /// Plain words, spaces and punctuation included.
    case text(String)
    /// A key or combination, such as ⌘F or Esc.
    case key(KeyCombo)
    /// Modifiers on their own, such as ⌘.
    case modifiers(KeyCombo.Modifiers)

    /// The piece as shown.
    public var display: String {
        switch self {
        case .text(let text): text
        case .key(let combo): combo.display
        case .modifiers(let modifiers): modifiers.display
        }
    }

    /// The piece as VoiceOver says it.
    public var spoken: String {
        switch self {
        case .text(let text): text
        case .key(let combo): combo.spoken
        case .modifiers(let modifiers): modifiers.spokenNames.joined(separator: " ")
        }
    }
}

/// What the shortcuts page says above its list, which also tells whether a shortcut is being recorded.
public enum ShortcutHint: Equatable, Sendable {
    /// How the page works; nothing is being recorded.
    case intro
    /// Waiting for new keys for an action.
    case recording(ShortcutAction)
    /// The keys pressed for an action were refused; still recording it.
    case refused(KeyCombo, ShortcutProblem, recording: ShortcutAction)
    /// An action has new keys.
    case saved(KeyCombo, for: ShortcutAction)
    /// Every shortcut is back to its default.
    case restored

    /// The action whose shortcut is being recorded, if any.
    public var recordingAction: ShortcutAction? {
        switch self {
        case .recording(let action), .refused(_, _, let action): action
        case .intro, .saved, .restored: nil
        }
    }

    /// Whether the hint says why keys were refused, which the page shows in the failed colour.
    public var isProblem: Bool {
        if case .refused = self { return true }
        return false
    }

    /// The hint's lines as the approved frames break them, each a run of words and keycaps.
    public var lines: [[HintPiece]] {
        let cancel: [HintPiece] = [.key(KeyCombo(.escape)), .text(" to cancel.")]
        switch self {
        case .intro:
            return [
                [.text("Choose an action to change its shortcut.")],
                [.text("Shortcuts work while Peeping Tom is active.")],
            ]
        case .recording(let action):
            return [[.text("Press new keys for \(action.title).")], [.text("Press ")] + cancel]
        case .refused(let combo, .taken(let owner), _):
            return [
                [.key(combo), .text(" is assigned to \(owner.title).")],
                [.text("Try another shortcut or press ")] + cancel,
            ]
        case .refused(let combo, .needsModifier, _):
            return [
                // "alone" only when nothing is held, which also keeps ⌥⇧Space's line to one row at 360 points.
                [
                    .key(combo),
                    .text("\(combo.modifiers.isEmpty ? " alone" : "") would \(Self.effect(of: combo.key))."),
                ],
                [.text("Add "), .modifiers(.command), .text(" or "), .modifiers(.control), .text(", or press ")]
                    + cancel,
            ]
        case .refused(let combo, .editsSearchField, _):
            let effect = [.left, .right].contains(combo.key) ? "move the cursor in" : "edit"
            return [
                [.key(combo), .text(" would \(effect) the search field.")],
                [.text("Try another shortcut or press ")] + cancel,
            ]
        case .saved(let combo, let action):
            // The approved frame ends on the keycap, with no full stop after it.
            return [[.text("\(action.title) now uses "), .key(combo)]]
        case .restored:
            return [[.text("Default shortcuts restored.")]]
        }
    }

    /// The same hint worded shorter where a long combination makes the first line too wide: a refusal names
    /// only the keys, and a saved shortcut drops the action, which its row shows.
    public var compactLines: [[HintPiece]] {
        var lines = lines
        switch self {
        case .refused(let combo, .taken, _): lines[0] = [.key(combo), .text(" is in use.")]
        case .refused(let combo, _, _): lines[0] = [.key(combo), .text(" can't be a shortcut.")]
        case .saved(let combo, _): lines[0] = [.text("Now uses "), .key(combo)]
        case .intro, .recording, .restored: break
        }
        return lines
    }

    /// The hint as one sentence for VoiceOver, every key spelled out.
    public var spoken: String {
        lines.map { $0.map(\.spoken).joined() }.joined(separator: " ")
    }

    /// What a key without ⌘ or ⌃ would do instead of running a shortcut.
    private static func effect(of key: KeyCombo.Key) -> String {
        switch key {
        case .tab: "move focus"
        case .delete, .forwardDelete: "edit the search field"
        default: "type in the search field"
        }
    }
}

/// Which combination runs each action.
public struct ShortcutMap: Codable, Equatable, Sendable {
    private var bindings: [ShortcutAction: KeyCombo]

    /// The approved defaults: ⌘F, ⌘R, ↑, ↓, Return, ⌘,, Esc and ⌘Q.
    public static let defaults = ShortcutMap(bindings: [
        .search: KeyCombo(.character("f"), .command),
        .refresh: KeyCombo(.character("r"), .command),
        .previous: KeyCombo(.up),
        .next: KeyCombo(.down),
        .open: KeyCombo(.returnKey),
        .settings: KeyCombo(.character(","), .command),
        .back: KeyCombo(.escape),
        .quit: KeyCombo(.character("q"), .command),
    ])

    /// The combination for an action.
    ///
    /// - Parameter action: The action.
    /// - Returns: Its combination; the default if none is saved.
    public func combo(for action: ShortcutAction) -> KeyCombo {
        bindings[action] ?? Self.defaults.bindings[action]!
    }

    /// The action a combination runs, if any.
    ///
    /// - Parameter combo: The pressed combination.
    /// - Returns: The action bound to it.
    public func action(for combo: KeyCombo) -> ShortcutAction? {
        ShortcutAction.allCases.first { self.combo(for: $0) == combo }
    }

    /// The map with every binding recording couldn't keep today put back to its action's default, for maps
    /// saved by earlier versions.
    ///
    /// - Parameter isTypable: Whether the keyboard types a lower-case character without modifiers.
    /// - Returns: The cleaned map.
    public func keepingRecordable(isTypable: (String) -> Bool) -> ShortcutMap {
        ShortcutMap(bindings: bindings.filter { $0.value.isRecordable(isTypable: isTypable) })
    }

    /// Binds a combination to an action, unless it can't be used or another action has it.
    ///
    /// - Parameters:
    ///   - combo: The new combination.
    ///   - action: The action to bind.
    /// - Throws: ``ShortcutProblem`` when the combination isn't kept.
    public mutating func assign(_ combo: KeyCombo, to action: ShortcutAction) throws(ShortcutProblem) {
        guard combo.isUsable else { throw .needsModifier }
        guard !combo.editsSearchField else { throw .editsSearchField }
        if let owner = self.action(for: combo), owner != action { throw .taken(by: owner) }
        bindings[action] = combo
    }
}
