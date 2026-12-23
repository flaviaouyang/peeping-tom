import Testing

@testable import PeepingTomCore

@Suite struct PaletteTests {
    @Test func contrastMatchesWCAGReferenceValues() {
        #expect(abs(Palette.contrast(0x000000, 0xFFFFFF) - 21) < 0.001)
        #expect(Palette.contrast(0x777777, 0x777777) == 1)
        // #767676 on white is the classic lightest grey that still passes 4.5:1.
        #expect(abs(Palette.contrast(0x767676, 0xFFFFFF) - 4.54) < 0.01)
        #expect(Palette.contrast(0x2230C8, 0xF2F0EA) == Palette.contrast(0xF2F0EA, 0x2230C8))
    }

    /// Body text in every role reaches 4.5:1 on the colours it sits on, in all six approved palettes.
    /// Every approved pair passes, so there are no known exceptions to list.
    @Test(arguments: PaletteID.allCases)
    func bodyTextContrast(_ id: PaletteID) {
        let palette = id.palette
        var pairs: [(String, UInt32, UInt32)] = []
        for (role, text) in [
            ("ink", palette.ink), ("inkMuted", palette.inkMuted), ("running", palette.running),
            ("failed", palette.failed),
        ] {
            pairs.append(("\(role) on ground", text, palette.ground))
            pairs.append(("\(role) on panel", text, palette.panel))
        }
        pairs.append(("logo on ground", palette.logo, palette.ground))
        pairs.append(("selectedInk on selected", palette.selectedInk, palette.selected))
        pairs.append(("accentInk on accent", palette.accentInk, palette.accent))
        for (name, text, background) in pairs {
            #expect(Palette.contrast(text, background) >= 4.5, "\(id.rawValue): \(name)")
        }
    }

    @Test func nightPalettesAreDarkAndDayPalettesLight() {
        for id in PaletteID.allCases {
            let palette = id.palette
            let groundIsDarker = Palette.contrast(palette.ground, 0x000000) < Palette.contrast(palette.ink, 0x000000)
            #expect(groundIsDarker == id.isNight, "\(id.rawValue)")
        }
    }

    @Test func dayPalettesFallBackToPageColoursForTheReader() {
        let day = PaletteID.pressDay.palette
        #expect(day.readerInk == day.ink && day.readerPaper == day.ground && day.sky == day.haze)
        let night = PaletteID.pressNight.palette
        #expect(night.readerInk == 0xF6E9CD && night.readerPaper == 0x20222C && night.sky == 0x383C51)
    }
}
