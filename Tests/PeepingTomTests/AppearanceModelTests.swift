import Foundation
import PeepingTomCore
import Testing

@testable import PeepingTom

@MainActor
@Test func appearanceIsRestoredAtLaunchAndSavedWhenChanged() {
    let suite = "com.example.appearance.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else {
        Issue.record("Could not create test preferences")
        return
    }
    defer {
        defaults.removePersistentDomain(forName: suite)
        Theme.palettes.choice = PaletteChoice()
    }
    let model = AppModel(loader: { [] }, defaults: defaults)
    #expect(model.appearance == AppearancePreferences())
    var applied: [AppearanceMode] = []
    model.applyAppearanceMode = { applied.append($0) }
    model.appearance.palettes.dark = .pineNight
    model.appearance.mode = .light
    #expect(applied == [.light])
    #expect(Theme.palettes.choice == PaletteChoice(light: .indigoDay, dark: .pineNight))
    Theme.palettes.choice = PaletteChoice()
    let relaunched = AppModel(loader: { [] }, defaults: defaults)
    #expect(relaunched.appearance == AppearancePreferences(mode: .light, palettes: model.appearance.palettes))
    #expect(Theme.palettes.choice == relaunched.appearance.palettes)
}

@MainActor
@Test func backFromAppearanceReturnsToSettings() {
    let model = AppModel(loader: { [] }, defaults: UserDefaults(suiteName: "com.example.appearance.back") ?? .standard)
    defer { UserDefaults.standard.removePersistentDomain(forName: "com.example.appearance.back") }
    model.screen = .appearance
    model.back()
    #expect(model.screen == .settings)
    model.screen = .appearance
    #expect(model.handle(KeyCombo(.escape)))
    #expect(model.screen == .settings)
}

@MainActor
@Test func appearanceModesMapToThePopoverAppearance() {
    #expect(AppearanceMode.system.appearance == nil)
    #expect(AppearanceMode.light.appearance?.name == .aqua)
    #expect(AppearanceMode.dark.appearance?.name == .darkAqua)
}
