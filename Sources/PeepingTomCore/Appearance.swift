import Foundation

/// Whether the popover follows macOS or always uses the light or the dark appearance.
public enum AppearanceMode: String, CaseIterable, Hashable, Sendable {
    /// Light or dark with macOS; the default.
    case system
    /// Always light, whatever macOS uses.
    case light
    /// Always dark, whatever macOS uses.
    case dark

    /// The name shown in Settings, such as "System".
    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// The palettes chosen for each appearance: one for light (day), one for dark (night).
public struct PaletteChoice: Hashable, Sendable {
    /// The palette used in the light appearance; always a day palette.
    public var light: PaletteID
    /// The palette used in the dark appearance; always a night palette.
    public var dark: PaletteID

    /// Creates a choice.
    ///
    /// - Parameters:
    ///   - light: A day palette; Indigo unless given.
    ///   - dark: A night palette; Press unless given.
    public init(light: PaletteID = .indigoDay, dark: PaletteID = .pressNight) {
        self.light = light
        self.dark = dark
    }
}

/// The appearance settings: the mode and the two palettes, each remembered on its own across launches.
public struct AppearancePreferences: Hashable, Sendable {
    /// Whether to follow macOS or override it.
    public var mode: AppearanceMode
    /// The light and the dark palette.
    public var palettes: PaletteChoice

    /// The keys the settings are saved under.
    enum Key {
        static let mode = "appearance"
        static let light = "lightPalette"
        static let dark = "darkPalette"
    }

    /// Creates settings.
    ///
    /// - Parameters:
    ///   - mode: System unless given.
    ///   - palettes: Indigo light and Press dark unless given.
    public init(mode: AppearanceMode = .system, palettes: PaletteChoice = PaletteChoice()) {
        self.mode = mode
        self.palettes = palettes
    }

    /// Reads the saved settings. Anything missing or unusable, such as a night palette saved for the light
    /// appearance, falls back to its default on its own.
    ///
    /// - Parameter defaults: Where the settings are saved.
    public init(defaults: UserDefaults) {
        let fallback = PaletteChoice()
        func palette(_ key: String, isNight: Bool) -> PaletteID? {
            defaults.string(forKey: key).flatMap(PaletteID.init).flatMap { $0.isNight == isNight ? $0 : nil }
        }
        self.init(
            mode: defaults.string(forKey: Key.mode).flatMap(AppearanceMode.init) ?? .system,
            palettes: PaletteChoice(
                light: palette(Key.light, isNight: false) ?? fallback.light,
                dark: palette(Key.dark, isNight: true) ?? fallback.dark))
    }

    /// Saves the settings for later launches.
    ///
    /// - Parameter defaults: Where to save them.
    public func save(to defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: Key.mode)
        defaults.set(palettes.light.rawValue, forKey: Key.light)
        defaults.set(palettes.dark.rawValue, forKey: Key.dark)
    }
}
