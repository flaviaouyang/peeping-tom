import AppKit
import CoreText
import PeepingTomCore
import SwiftUI
import Synchronization

/// Holds the palette choice for views to observe; every ``Theme`` colour reads it when it resolves.
@MainActor
@Observable
final class PaletteStore {
    /// The palettes in use. Views that must recolour when it changes take it as their identity.
    var choice = PaletteChoice() {
        didSet { Theme.resolvedChoice.withLock { $0 = choice } }
    }
}

/// The Morning Paper look: colours and type from the approved design. Each colour
/// takes the chosen light or dark palette by the appearance it is drawn in, so keep every colour here.
enum Theme {
    /// The chosen palettes, Indigo by day and Press by night unless changed.
    @MainActor static let palettes = PaletteStore()

    /// A copy of the choice that colours can read from any thread while resolving.
    fileprivate static let resolvedChoice = Mutex(PaletteChoice())

    /// Page colour of the popover.
    static let ground = color(\.ground)
    /// Fields, buttons and the overview band.
    static let panel = color(\.panel)
    /// Text and lines.
    static let ink = color(\.ink)
    /// Secondary text.
    static let inkMuted = color(\.inkMuted)
    /// Hairlines between rows.
    static let line = color(\.line)
    /// A selected row or control.
    static let selected = color(\.selected)
    /// Text on the selected colour.
    static let selectedInk = color(\.selectedInk)
    /// A running job.
    static let running = color(\.running)
    /// A failed last run.
    static let failed = color(\.failed)
    /// Lamp and lit windows in the scene.
    static let glow = color(\.glow)
    /// The sky in the scene's window by day; the lamp's light at night.
    static let haze = color(\.haze)
    /// The reader's ink in the scene.
    static let readerInk = color(\.readerInk)
    /// The reader's paper in the scene.
    static let readerPaper = color(\.readerPaper)
    /// The sky in the scene's window.
    static let sky = color(\.sky)
    /// A vendor's one-colour logo: black in light, white in dark.
    static let logo = color(\.logo)

    /// The reader's ink laid over the reader's paper, as the night scene dims its lines and fades its glow.
    ///
    /// - Parameter share: How much ink, from 0 to 1.
    /// - Returns: A colour that resolves in the chosen palette, rounded per sRGB channel as the design mixes it.
    static func readerMix(_ share: Double) -> Color {
        color { Palette.mix($0.readerInk, over: $0.readerPaper, share: share) }
    }

    /// One fixed colour, the same in either appearance; for showing a palette that isn't in use.
    ///
    /// - Parameter rgb: A 24-bit RGB value such as `0x2230C8`.
    /// - Returns: The colour in sRGB.
    static func fixed(_ rgb: UInt32) -> Color { Color(nsColor: nsColor(rgb)) }

    /// A colour that takes one role from the chosen light or dark palette, by the appearance it is resolved in.
    private static func color(_ role: KeyPath<Palette, UInt32> & Sendable) -> Color {
        color { $0[keyPath: role] }
    }

    /// A colour computed from the chosen light or dark palette, by the appearance it is resolved in.
    private static func color(_ value: @escaping @Sendable (Palette) -> UInt32) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let choice = resolvedChoice.withLock { $0 }
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return nsColor(value((isDark ? choice.dark : choice.light).palette))
            })
    }

    private static func nsColor(_ rgb: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }

    /// Corner radius of fields and buttons.
    static let controlRadius: CGFloat = 2
    /// Corner radius of the popover's panels.
    static let panelRadius: CGFloat = 12

    /// Cormorant Garamond italic, for titles (semibold) and section titles (medium).
    ///
    /// - Parameters:
    ///   - size: Point size.
    ///   - weight: Medium or semibold.
    /// - Returns: The matching face.
    static func display(_ size: CGFloat, _ weight: DisplayWeight = .medium) -> Font {
        .custom("CormorantGaramond-\(weight.rawValue)Italic", fixedSize: size)
    }

    /// The weights of Cormorant Garamond the design uses.
    enum DisplayWeight: String {
        case medium = "Medium"
        case semibold = "SemiBold"
    }

    /// The system font with digits of one width, for the schedule's rows: its letters are taller than the other
    /// faces' at these sizes, so a list reads at a glance.
    ///
    /// - Parameters:
    ///   - size: Point size.
    ///   - weight: Regular unless given.
    /// - Returns: The matching face.
    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }

    /// IBM Plex Mono, for everything that is neither a title nor in the schedule's rows.
    ///
    /// - Parameters:
    ///   - size: Point size.
    ///   - weight: Regular, medium or semibold.
    ///   - italic: Whether to use the italic (only for regular).
    /// - Returns: The matching face.
    static func mono(_ size: CGFloat, _ weight: MonoWeight = .regular, italic: Bool = false) -> Font {
        .custom(italic ? "IBMPlexMono-Italic" : weight.postScriptName, fixedSize: size)
    }

    /// The bundled weights of IBM Plex Mono.
    enum MonoWeight {
        case regular, medium, semibold

        var postScriptName: String {
            switch self {
            case .regular: "IBMPlexMono-Regular"
            case .medium: "IBMPlexMono-Medium"
            case .semibold: "IBMPlexMono-SemiBold"
            }
        }
    }

    /// PostScript names of every face the theme uses.
    static let faceNames = [
        "CormorantGaramond-SemiBoldItalic", "CormorantGaramond-MediumItalic",
        "IBMPlexMono-Regular", "IBMPlexMono-Italic", "IBMPlexMono-Medium",
        "IBMPlexMono-SemiBold",
    ]

    /// Faces the theme uses that could not be loaded; empty when the fonts are registered.
    static var missingFaces: [String] { faceNames.filter { NSFont(name: $0, size: 12) == nil } }

    /// Registers the bundled fonts for this process. Call once at launch.
    static func registerFonts() {
        guard let folder = resourceFolder("Fonts"),
            let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return }
        let fonts = urls.filter { $0.pathExtension == "ttf" }
        CTFontManagerRegisterFontURLs(fonts as CFArray, .process, true, nil)
    }

}

/// A bundled resource folder: in the app's Resources, or in SwiftPM's resource bundle beside the executable when
/// run with `swift run` or in snapshot mode. Not `Bundle.module`, which looks in the app's root and breaks signing.
///
/// - Parameter name: The folder's name, such as "Fonts".
/// - Returns: Its URL, or `nil` if it isn't bundled.
func resourceFolder(_ name: String) -> URL? {
    if let inApp = Bundle.main.url(forResource: name, withExtension: nil) { return inApp }
    let built = Bundle.main.bundleURL.appending(path: "PeepingTom_PeepingTom.bundle")
    return Bundle(url: built)?.url(forResource: name, withExtension: nil)
}
