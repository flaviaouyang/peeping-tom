import AppKit
import PeepingTomCore

/// The status item: Tom alone, or with every vendor's mark and two stacked numbers.
@MainActor
enum MenuBarUsage {
    private static let height: CGFloat = 22
    private static let markSize: CGFloat = 16
    private static let groupGap: CGFloat = 14
    private static let markGap: CGFloat = 5
    /// How far the red pill reaches beyond its number, and so also the room left after the last one.
    private static let pillPadding: CGFloat = 3
    /// The distance from the image's middle to the middle of each line.
    private static let lineOffset: CGFloat = 5.25
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold)
    private static let alert = NSColor(srgbRed: 0xD9 / 255, green: 0x3A / 255, blue: 0x30 / 255, alpha: 1)

    /// Shows the numbers on the status item, or the plain icon without any.
    ///
    /// - Parameters:
    ///   - numbers: The numbers, or nil for the icon alone.
    ///   - item: The status item.
    static func show(_ numbers: UsageMenuBar?, on item: NSStatusItem) {
        item.length = numbers == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength
        item.button?.image = numbers.map(image) ?? DialIcon.tom.templateImage(description: "Peeping Tom")
        item.button?.setAccessibilityLabel(numbers?.accessibilityLabel ?? "Peeping Tom")
    }

    /// Tom and the numbers, inked to suit the menu bar each time they are drawn. A template image would lose the red.
    ///
    /// - Parameter numbers: The numbers.
    /// - Returns: The image.
    static func image(_ numbers: UsageMenuBar) -> NSImage {
        let tom = DialIcon.tom.templateImage(description: "Peeping Tom")
        let columns = numbers.vendors.map { entry in
            max(width(entry.session.text), width(entry.weekly.text))
        }
        let total = columns.reduce(tom.size.width + pillPadding) { $0 + groupGap + markSize + markGap + $1 }
        let image = NSImage(size: CGSize(width: total.rounded(.up), height: height), flipped: true) { _ in
            let appearances: [NSAppearance.Name] = [.aqua, .darkAqua, .vibrantLight, .vibrantDark]
            let match = NSAppearance.currentDrawing().bestMatch(from: appearances)
            let ink: NSColor = match == .darkAqua || match == .vibrantDark ? .white : .black
            var x: CGFloat = 0
            tom.tinted(ink).draw(in: centred(x: x, size: tom.size))
            x += tom.size.width
            for (entry, column) in zip(numbers.vendors, columns) {
                x += groupGap
                VendorLogo.draw(entry.vendor, in: centred(x: x, size: CGSize(width: markSize, height: markSize)), ink)
                x += markSize + markGap + column
                draw(entry.session, right: x, middle: height / 2 - lineOffset, ink: ink)
                draw(entry.weekly, right: x, middle: height / 2 + lineOffset, ink: ink)
            }
            return true
        }
        // Drawn anew each time, so the ink follows the menu bar.
        image.cacheMode = .never
        image.accessibilityDescription = numbers.accessibilityLabel
        return image
    }

    private static func centred(x: CGFloat, size: CGSize) -> CGRect {
        CGRect(origin: CGPoint(x: x, y: (height - size.height) / 2), size: size)
    }

    private static func width(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func draw(_ figure: UsageMenuBar.Figure, right: CGFloat, middle: CGFloat, ink: NSColor) {
        let width = width(figure.text)
        if figure.needsAttention {
            alert.setFill()
            let pill = CGRect(
                x: right - width - pillPadding, y: middle - lineOffset, width: width + 2 * pillPadding,
                height: 2 * lineOffset)
            NSBezierPath(roundedRect: pill, xRadius: 3, yRadius: 3).fill()
        }
        // Centres the capitals on the line.
        let origin = CGPoint(x: right - width, y: middle + font.capHeight / 2 - font.ascender)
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
