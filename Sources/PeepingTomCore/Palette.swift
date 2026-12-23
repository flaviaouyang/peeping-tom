import Foundation

/// One of the six approved colour palettes: Indigo, Press or Pine, by day (light) or by night (dark).
public enum PaletteID: String, CaseIterable, Hashable, Sendable {
    /// Indigo ink on warm paper; the default for the light appearance.
    case indigoDay = "indigo-day"
    /// Navy ink on newsprint cream, with a brick accent.
    case pressDay = "press-day"
    /// Deep green ink on pale sage paper.
    case pineDay = "pine-day"
    /// Pale lavender ink on deep indigo.
    case indigoNight = "indigo-night"
    /// Cream ink on charcoal, with an amber accent; the default for the dark appearance.
    case pressNight = "press-night"
    /// Mint ink on dark teal.
    case pineNight = "pine-night"

    /// Whether the palette is for the dark appearance.
    public var isNight: Bool {
        switch self {
        case .indigoDay, .pressDay, .pineDay: false
        case .indigoNight, .pressNight, .pineNight: true
        }
    }

    /// The palette's name, the same by day and by night, such as "Indigo".
    public var name: String {
        switch self {
        case .indigoDay, .indigoNight: "Indigo"
        case .pressDay, .pressNight: "Press"
        case .pineDay, .pineNight: "Pine"
        }
    }

    /// The day or the night palettes, in the order Settings lists them.
    ///
    /// - Parameter isNight: Whether to list the night palettes.
    /// - Returns: Indigo, Press and Pine for that appearance.
    public static func all(isNight: Bool) -> [PaletteID] { allCases.filter { $0.isNight == isNight } }

    /// The palette's colours.
    public var palette: Palette {
        switch self {
        case .indigoDay: .indigoDay
        case .pressDay: .pressDay
        case .pineDay: .pineDay
        case .indigoNight: .indigoNight
        case .pressNight: .pressNight
        case .pineNight: .pineNight
        }
    }
}

/// The colour roles of one palette, each a 24-bit RGB value such as `0x2230C8`.
public struct Palette: Hashable, Sendable {
    /// Page colour of the popover.
    public let ground: UInt32
    /// Fields, buttons and the overview band.
    public let panel: UInt32
    /// Text and lines.
    public let ink: UInt32
    /// Secondary text.
    public let inkMuted: UInt32
    /// Hairlines between rows.
    public let line: UInt32
    /// The colour that stands for the palette in its strip on the Appearance page.
    public let accent: UInt32
    /// Text on the accent.
    public let accentInk: UInt32
    /// A selected row or control.
    public let selected: UInt32
    /// Text on the selected colour.
    public let selectedInk: UInt32
    /// A running job.
    public let running: UInt32
    /// A failed last run.
    public let failed: UInt32
    /// Lamp and lit windows in the scene.
    public let glow: UInt32
    /// The light around the lamp at night, and the window's sky by day.
    public let haze: UInt32
    /// The reader's ink in the scene; the page ink by day.
    public let readerInk: UInt32
    /// The reader's paper in the scene; the page colour by day.
    public let readerPaper: UInt32
    /// The sky in the scene's window; the haze by day.
    public let sky: UInt32
    /// A vendor's one-colour logo, whose owner allows only black or white: black by day, white by night.
    public let logo: UInt32

    /// Colours in the order of the approved table: ground, panel, ink, muted ink, line, accent, accent text,
    /// selected, selected text, running, failed, glow, haze, then for night reader ink, reader paper and sky.
    private init(_ hex: [UInt32]) {
        (ground, panel, ink, inkMuted, line) = (hex[0], hex[1], hex[2], hex[3], hex[4])
        (accent, accentInk, selected, selectedInk) = (hex[5], hex[6], hex[7], hex[8])
        (running, failed, glow, haze) = (hex[9], hex[10], hex[11], hex[12])
        let isNight = hex.count == 16
        readerInk = isNight ? hex[13] : ink
        readerPaper = isNight ? hex[14] : ground
        sky = isNight ? hex[15] : haze
        logo = isNight ? 0xFFFFFF : 0x000000
    }

    // The approved study values (design handoff, 13 December 2026).
    static let indigoDay = Palette([
        0xF2F0EA, 0xE9E8F1, 0x2230C8, 0x4F57B8, 0xB9BCE0, 0x2230C8, 0xF2F0EA, 0x2230C8, 0xF2F0EA, 0x2F6B3A,
        0xB3261E, 0xFFCD63, 0xE0E4F6,
    ])
    static let pressDay = Palette([
        0xF7F0DF, 0xEEE3CC, 0x232D42, 0x525B6B, 0xC5BCA7, 0x913922, 0xFFF8E8, 0x232D42, 0xFFF8E8, 0x29643F,
        0xA01E38, 0xFFB648, 0xE5DAC2,
    ])
    static let pineDay = Palette([
        0xF2F3E9, 0xE1E9DF, 0x154C42, 0x44615A, 0xACC3B7, 0x155848, 0xF7F9ED, 0x154C42, 0xF7F9ED, 0x286139,
        0xA32D32, 0xFFC75F, 0xD3E4DD,
    ])
    static let indigoNight = Palette([
        0x191D52, 0x272E69, 0xE2E5FF, 0xB9C2F4, 0x596395, 0xACBAFF, 0x141949, 0xE2E5FF, 0x191D52, 0x91E1B3,
        0xFFAEAA, 0xFFCD63, 0x464D84, 0xE2E5FF, 0x191D52, 0x30377C,
    ])
    static let pressNight = Palette([
        0x20222C, 0x30323F, 0xF6E9CD, 0xC9BFAE, 0x625F60, 0xF3BD74, 0x282028, 0xF6E9CD, 0x20222C, 0x90D7B0,
        0xFFA9A6, 0xFFC45E, 0x424557, 0xF6E9CD, 0x20222C, 0x383C51,
    ])
    static let pineNight = Palette([
        0x102F30, 0x1B4040, 0xD6F1DE, 0xAACFC2, 0x4D756C, 0x85D5B4, 0x102F30, 0xD6F1DE, 0x102F30, 0x9BE1A4,
        0xFFB0A0, 0xFFD16E, 0x375E58, 0xD6F1DE, 0x102F30, 0x244D50,
    ])

    /// The WCAG 2 contrast ratio between two colours, from 1 (none) to 21 (black on white).
    ///
    /// - Parameters:
    ///   - first: A 24-bit RGB colour.
    ///   - second: Another 24-bit RGB colour.
    /// - Returns: The lighter colour's relative luminance plus 0.05, over the darker one's plus 0.05.
    public static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let (lighter, darker) = (max(luminance(first), luminance(second)), min(luminance(first), luminance(second)))
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// One colour laid over another at a share, per sRGB channel and rounded, as CSS `color-mix(in srgb)` does.
    ///
    /// - Parameters:
    ///   - top: The colour mixed in, a 24-bit RGB value.
    ///   - bottom: The colour under it.
    ///   - share: How much of `top` to take, from 0 (none) to 1 (all); values outside are clamped.
    /// - Returns: `round(bottom + share × (top − bottom))` in each channel.
    ///
    /// For example, the Indigo night scene dims its lines with `mix(0xE2E5FF, over: 0x191D52, share: 0.63)`,
    /// which is `0x989BBF`.
    public static func mix(_ top: UInt32, over bottom: UInt32, share: Double) -> UInt32 {
        let share = min(max(share, 0), 1)
        return [16, 8, 0].reduce(0) { result, shift in
            let (upper, lower) = (Double((top >> shift) & 0xFF), Double((bottom >> shift) & 0xFF))
            return result | UInt32((lower + share * (upper - lower)).rounded()) << shift
        }
    }

    /// WCAG relative luminance of an sRGB colour.
    private static func luminance(_ rgb: UInt32) -> Double {
        func linear(_ shift: UInt32) -> Double {
            let channel = Double((rgb >> shift) & 0xFF) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}
