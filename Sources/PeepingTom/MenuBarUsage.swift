import AppKit
import PeepingTomCore

/// The status item: Tom, a cup beside him while the Mac is kept awake, and every vendor's mark and two stacked
/// numbers when they are on.
@MainActor
enum MenuBarUsage {
    private static let height: CGFloat = 22
    private static let markSize: CGFloat = 16
    /// Between Tom and the cup.
    private static let cupGap: CGFloat = 2
    private static let groupGap: CGFloat = 14
    private static let markGap: CGFloat = 5
    /// How far the red pill reaches beyond its number, on each side.
    static let pillPadding: CGFloat = 3
    /// The distance from the image's middle to the middle of each line.
    private static let lineOffset: CGFloat = 5.25
    /// How much shorter the red pill is than its line, so that two of them stay apart.
    private static let pillGap: CGFloat = 1.5
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
    /// Lighter, so that two dashes don't look like an equals sign.
    private static let unknownFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    private static let alert = NSColor(srgbRed: 0xD9 / 255, green: 0x3A / 255, blue: 0x30 / 255, alpha: 1)

    /// Shows the numbers and the cup on the status item, or the plain icon without either.
    ///
    /// - Parameters:
    ///   - numbers: The numbers, or nil for none.
    ///   - isAwake: Whether the Mac is being kept awake.
    ///   - item: The status item.
    static func show(_ numbers: UsageMenuBar?, isAwake: Bool, on item: NSStatusItem) {
        let isPlain = numbers == nil && !isAwake
        item.length = isPlain ? NSStatusItem.squareLength : NSStatusItem.variableLength
        item.button?.image =
            isPlain ? DialIcon.tom.templateImage(description: "Peeping Tom") : image(numbers, isAwake: isAwake)
        item.button?.setAccessibilityLabel(label(numbers, isAwake: isAwake))
    }

    private static func label(_ numbers: UsageMenuBar?, isAwake: Bool) -> String {
        (numbers?.accessibilityLabel ?? "Peeping Tom") + (isAwake ? ". Keeping your Mac awake" : "")
    }

    /// Tom, the cup and the numbers, inked to suit the menu bar each time they are drawn. A template image would lose the red.
    ///
    /// - Parameters:
    ///   - numbers: The numbers, or nil for none.
    ///   - isAwake: Whether to draw the cup.
    /// - Returns: The image.
    static func image(_ numbers: UsageMenuBar?, isAwake: Bool = false) -> NSImage {
        let tom = DialIcon.tom.templateImage(description: "Peeping Tom")
        let cup = isAwake ? DialIcon.cup.templateImage(description: "") : nil
        let vendors = numbers?.vendors ?? []
        // Any number but 100% fits the usual width, so the marks keep their places.
        let usual = ("99%" as NSString).size(withAttributes: [.font: font]).width
        let columns = vendors.map { entry in
            let figures = [entry.session, entry.weekly]
            return (
                text: figures.map(width).reduce(usual, max),
                padding: figures.contains(where: \.needsAttention) ? pillPadding : 0
            )
        }
        let total = columns.reduce(tom.size.width + (cup.map { cupGap + $0.size.width } ?? 0)) {
            $0 + groupGap + markSize + markGap + $1.text + 2 * $1.padding
        }
        let image = NSImage(size: CGSize(width: total.rounded(.up), height: height), flipped: true) { _ in
            let appearances: [NSAppearance.Name] = [.aqua, .darkAqua, .vibrantLight, .vibrantDark]
            let match = NSAppearance.currentDrawing().bestMatch(from: appearances)
            let ink: NSColor = match == .darkAqua || match == .vibrantDark ? .white : .black
            var x: CGFloat = 0
            tom.tinted(ink).draw(in: centred(x: x, size: tom.size))
            x += tom.size.width
            if let cup {
                x += cupGap
                cup.tinted(ink).draw(in: centred(x: x, size: cup.size))
                x += cup.size.width
            }
            for (entry, column) in zip(vendors, columns) {
                x += groupGap
                VendorLogo.draw(entry.vendor, in: centred(x: x, size: CGSize(width: markSize, height: markSize)), ink)
                x += markSize + markGap + column.padding + column.text
                draw(entry.session, right: x, line: -1, ink: ink)
                draw(entry.weekly, right: x, line: 1, ink: ink)
                x += column.padding
            }
            return true
        }
        // Drawn anew each time, so the ink follows the menu bar.
        image.cacheMode = .never
        image.accessibilityDescription = label(numbers, isAwake: isAwake)
        return image
    }

    private static func centred(x: CGFloat, size: CGSize) -> CGRect {
        CGRect(origin: CGPoint(x: x, y: (height - size.height) / 2), size: size)
    }

    private static func font(_ figure: UsageMenuBar.Figure) -> NSFont {
        figure.percent == nil ? unknownFont : font
    }

    private static func width(_ figure: UsageMenuBar.Figure) -> CGFloat {
        (figure.text as NSString).size(withAttributes: [.font: font(figure)]).width
    }

    /// The middle of a line: -1 for the upper one, 1 for the lower one.
    private static func middle(_ line: CGFloat) -> CGFloat { height / 2 + line * lineOffset }

    /// The red pill behind a number.
    ///
    /// - Parameters:
    ///   - right: Where the number ends.
    ///   - line: -1 for the upper line, 1 for the lower one.
    ///   - width: The number's width.
    /// - Returns: The pill's frame in the image.
    static func pill(right: CGFloat, line: CGFloat, width: CGFloat) -> CGRect {
        CGRect(x: right - width, y: middle(line), width: width, height: 0)
            .insetBy(dx: -pillPadding, dy: pillGap / 2 - lineOffset)
    }

    private static func draw(_ figure: UsageMenuBar.Figure, right: CGFloat, line: CGFloat, ink: NSColor) {
        let (font, width) = (font(figure), width(figure))
        if figure.needsAttention {
            alert.setFill()
            NSBezierPath(roundedRect: pill(right: right, line: line, width: width), xRadius: 3, yRadius: 3).fill()
        }
        // Centres the capitals on the line.
        let origin = CGPoint(x: right - width, y: middle(line) + font.capHeight / 2 - font.ascender)
        (figure.text as NSString).draw(
            at: origin, withAttributes: [.font: font, .foregroundColor: figure.needsAttention ? .white : ink])
    }
}

extension NSImage {
    /// The image's shape in one colour.
    ///
    /// - Parameter color: The colour.
    /// - Returns: A resolution-independent copy.
    func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { bounds in
            self.draw(in: bounds)
            color.set()
            bounds.fill(using: .sourceAtop)
            return true
        }
    }
}
