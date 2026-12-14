import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct AppearanceTests {
    /// A throwaway preferences domain, emptied when the test ends.
    private static func withDefaults(_ body: (UserDefaults) -> Void) {
        let suite = "com.example.appearance.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            Issue.record("Could not create test preferences")
            return
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        body(defaults)
    }

    @Test func defaultsAreSystemIndigoLightAndPressDark() {
        Self.withDefaults { defaults in
            let preferences = AppearancePreferences(defaults: defaults)
            #expect(preferences == AppearancePreferences())
            #expect(preferences.mode == .system)
            #expect(preferences.palettes == PaletteChoice(light: .indigoDay, dark: .pressNight))
        }
    }

    @Test func savedChoicesComeBack() {
        Self.withDefaults { defaults in
            let chosen = AppearancePreferences(
                mode: .dark, palettes: PaletteChoice(light: .pineDay, dark: .indigoNight))
            chosen.save(to: defaults)
            #expect(AppearancePreferences(defaults: defaults) == chosen)
        }
    }

    @Test func lightAndDarkPalettesAreRememberedIndependently() {
        Self.withDefaults { defaults in
            var preferences = AppearancePreferences(defaults: defaults)
            preferences.palettes.dark = .pineNight
            preferences.save(to: defaults)
            preferences.palettes.light = .pressDay
            preferences.save(to: defaults)
            let restored = AppearancePreferences(defaults: defaults)
            #expect(restored.palettes == PaletteChoice(light: .pressDay, dark: .pineNight))
            #expect(restored.mode == .system)
        }
    }

    @Test func unusableValuesFallBackOneByOne() {
        Self.withDefaults { defaults in
            defaults.set("sepia", forKey: "appearance")
            defaults.set("press-night", forKey: "lightPalette")
            defaults.set("pine-night", forKey: "darkPalette")
            let preferences = AppearancePreferences(defaults: defaults)
            #expect(preferences.mode == .system)
            #expect(preferences.palettes == PaletteChoice(light: .indigoDay, dark: .pineNight))
        }
    }

    @Test func modeTitles() {
        #expect(AppearanceMode.allCases.map(\.title) == ["System", "Light", "Dark"])
    }

    @Test func palettesAreListedByNameForEachAppearance() {
        #expect(PaletteID.all(isNight: false) == [.indigoDay, .pressDay, .pineDay])
        #expect(PaletteID.all(isNight: true).map(\.name) == ["Indigo", "Press", "Pine"])
    }

    /// The night scene's dimmed, faint and glow-centre colours, from the table in the night scene spec.
    @Test(
        arguments: [
            (PaletteID.indigoNight, 0x989BBF, 0x8A8DB3, 0x454978),
            (.pressNight, 0xA79F91, 0x989186, 0x4F4E4F),
            (.pineNight, 0x8DA99E, 0x7F9C91, 0x3C5A56),
        ] as [(PaletteID, UInt32, UInt32, UInt32)])
    func readerMixes(_ id: PaletteID, dim: UInt32, faint: UInt32, glowCentre: UInt32) {
        let palette = id.palette
        #expect(Palette.mix(palette.readerInk, over: palette.readerPaper, share: 0.63) == dim)
        #expect(Palette.mix(palette.readerInk, over: palette.readerPaper, share: 0.56) == faint)
        #expect(Palette.mix(palette.readerInk, over: palette.readerPaper, share: 0.22) == glowCentre)
    }

    @Test func mixEnds() {
        #expect(Palette.mix(0x123456, over: 0xABCDEF, share: 0) == 0xABCDEF)
        #expect(Palette.mix(0x123456, over: 0xABCDEF, share: 1) == 0x123456)
    }

    @Test func mixClampsTheShare() {
        #expect(Palette.mix(0x000000, over: 0xFFFFFF, share: 2) == 0x000000)
        #expect(Palette.mix(0x000000, over: 0xFFFFFF, share: -1) == 0xFFFFFF)
        #expect(Palette.mix(0xFFFFFF, over: 0x000000, share: .infinity) == 0xFFFFFF)
    }
}
