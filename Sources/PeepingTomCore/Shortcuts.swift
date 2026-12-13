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
}

/// A key with its modifiers, such as ⌘R or ↑.
public struct KeyCombo: Hashable, Codable, Sendable {
    /// A key, named when it has no character of its own.
    public enum Key: Hashable, Codable, Sendable {
        /// A key that types a character; stored lower case.
        case character(String)
        case up, down, left, right, returnKey, escape, tab, space, delete
    }

    /// Modifier keys, in the order macOS writes them: ⌃ ⌥ ⇧ ⌘.
    public struct Modifiers: OptionSet, Hashable, Codable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    public var key: Key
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
    public var display: String {
        let marks: [(Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let prefix = marks.filter { modifiers.contains($0.0) }.map(\.1).joined()
        let name: String =
            switch key {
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
            }
        return prefix + name
    }

    /// Whether it can be a shortcut: a typing key needs ⌘, ⌃ or ⌥, or it would end up in the search field.
    public var isUsable: Bool {
        switch key {
        case .character, .space, .delete: !modifiers.isDisjoint(with: [.command, .control, .option])
        default: true
        }
    }
}

/// Why a combination can't be assigned.
public enum ShortcutProblem: Error, Equatable, Sendable {
    /// Another action already uses it.
    case taken(by: ShortcutAction)
    /// A typing key without ⌘, ⌃ or ⌥.
    case needsModifier

    /// What to tell the person recording it.
    ///
    /// - Parameter combo: The combination they pressed.
    /// - Returns: A sentence saying why it wasn't kept.
    public func message(for combo: KeyCombo) -> String {
        switch self {
        case .taken(let action): "\(combo.display) is already \(action.title). Press another, or click again to cancel."
        case .needsModifier: "\(combo.display) alone would type in the search field. Add ⌘, ⌃ or ⌥."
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

    /// Binds a combination to an action, unless it can't be used or another action has it.
    ///
    /// - Parameters:
    ///   - combo: The new combination.
    ///   - action: The action to bind.
    /// - Throws: ``ShortcutProblem`` when the combination isn't kept.
    public mutating func assign(_ combo: KeyCombo, to action: ShortcutAction) throws(ShortcutProblem) {
        guard combo.isUsable else { throw .needsModifier }
        if let owner = self.action(for: combo), owner != action { throw .taken(by: owner) }
        bindings[action] = combo
    }
}
