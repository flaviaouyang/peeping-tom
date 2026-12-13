import AppKit
import CoreText
import SwiftUI

/// The Morning Paper look: colours and type from the approved v3 design (Doop canvas, theme `hours`).
/// Colours are not final; keep every colour here so a later palette is a one-file change.
enum Theme {
    /// Page colour of the popover.
    static let ground = Color(hex: 0xF2F0EA)
    /// Fields, buttons and the overview band.
    static let panel = Color(hex: 0xE9E8F1)
    /// Text and lines.
    static let ink = Color(hex: 0x2230C8)
    /// Secondary text.
    static let inkMuted = Color(hex: 0x4F57B8)
    /// Hairlines between rows.
    static let line = Color(hex: 0xB9BCE0)
    /// The next job's row.
    static let accent = Color(hex: 0x2230C8)
    /// Text on the accent.
    static let accentInk = Color(hex: 0xF2F0EA)
    /// A running job.
    static let running = Color(hex: 0x2F6B3A)
    /// A failed last run.
    static let failed = Color(hex: 0xB3261E)
    /// Lamp and lit windows in the scene.
    static let glow = Color(hex: 0xFFCD63)
    /// The sky in the scene's window by day.
    static let haze = Color(hex: 0xE0E4F6)
    /// Light ink at night.
    static let nightInk = Color(hex: 0xE2E5FF)
    /// Paper at night.
    static let nightPaper = Color(hex: 0x191D52)
    /// Sky at night.
    static let nightSky = Color(hex: 0x30377C)

    /// Corner radius of fields and buttons.
    static let controlRadius: CGFloat = 2
    /// Corner radius of the popover's panels.
    static let panelRadius: CGFloat = 12

    /// Cormorant Garamond, for titles (semibold italic), section titles (medium italic) and job names
    /// (medium upright).
    ///
    /// - Parameters:
    ///   - size: Point size.
    ///   - weight: Medium or semibold.
    ///   - italic: Whether to use the italic.
    /// - Returns: The matching face.
    static func display(_ size: CGFloat, _ weight: DisplayWeight = .medium, italic: Bool = true) -> Font {
        .custom("CormorantGaramond-\(weight.rawValue)\(italic ? "Italic" : "")", fixedSize: size)
    }

    /// The weights of Cormorant Garamond the design uses.
    enum DisplayWeight: String {
        case medium = "Medium"
        case semibold = "SemiBold"
    }

    /// IBM Plex Mono, for everything that is not a title.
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
        "CormorantGaramond-SemiBoldItalic", "CormorantGaramond-MediumItalic", "CormorantGaramond-Medium",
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

extension Color {
    /// A colour from a 24-bit RGB value such as `0x2230C8`.
    ///
    /// - Parameter hex: Red, green and blue, 8 bits each.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
