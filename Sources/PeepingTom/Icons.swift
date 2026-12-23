import AppKit
import PeepingTomCore
import SwiftUI

extension Path {
    /// A path from SVG path data, in the data's own coordinates; empty if the data can't be read.
    ///
    /// - Parameter data: The `d` attribute of an SVG path.
    init(svg data: String) {
        self.init()
        for element in PathData.elements(data) ?? [] {
            switch element {
            case .move(let point): move(to: point)
            case .line(let point): addLine(to: point)
            case .quadCurve(let point, let control): addQuadCurve(to: point, control: control)
            case .curve(let point, let control1, let control2):
                addCurve(to: point, control1: control1, control2: control2)
            case .closeSubpath: closeSubpath()
            }
        }
    }
}

/// The Dial icons from the approved frames, drawn at their design size in points, where one view box unit is one
/// point, with the design's stroke widths and round caps and joins.
enum DialIcon: CaseIterable {
    case settings, calendar, back, search, clear, plus, copy, open, chevron, spinner
    /// State marks: a filled dot, a triangle, a ring and four corners.
    case running, failed, off, notLoaded
    /// The large triangle at the head of the Disk page while something is over a limit.
    case attention
    /// The index card that marks a job on its details page.
    case index
    /// An eye struck through, which hides a job or section from the list, and an open eye, which puts it back.
    case hide, putBack
    /// Tom peeping over his paper, in the menu bar: the app icon redrawn on an 18-point grid of whole pixels.
    case tom
    /// A steaming cup on the same grid, beside Tom while the Mac is kept awake.
    case cup

    /// The path data, its view box size, and its stroke width, or `nil` for a filled shape.
    private var spec: (data: String, size: CGSize, stroke: CGFloat?) {
        switch self {
        case .settings:
            (
                "M1.5 5H4M8 5H14.5M1.5 11H8M12 11H14.5M8 5a2 2 0 1 1-4 0a2 2 0 1 1 4 0M12 11a2 2 0 1 1-4 0a2 2 0 1 1 4 0",
                CGSize(width: 16, height: 16), 1.6
            )
        case .calendar:
            (
                "M3 2.5H11Q13 2.5 13 4.5V11Q13 13 11 13H3Q1 13 1 11V4.5Q1 2.5 3 2.5ZM4 1V4M10 1V4M1 6H13M4 9H6",
                CGSize(width: 14, height: 14), 1.6
            )
        case .back: ("M6 1L1 6L6 11M1 6H11", CGSize(width: 12, height: 12), 1.6)
        case .search: ("M9 5A4 4 0 1 1 1 5A4 4 0 1 1 9 5M8 8L11 11", CGSize(width: 12, height: 12), 1.6)
        case .clear: ("M1.5 1.5L8.5 8.5M8.5 1.5L1.5 8.5", CGSize(width: 10, height: 10), 1.6)
        case .plus: ("M5 1V9M1 5H9", CGSize(width: 10, height: 10), 1.6)
        case .copy: ("M1 8V2Q1 1 2 1H7M4 4H10V11H4Z", CGSize(width: 11, height: 12), 1.35)
        case .open: ("M1 9L9 1M2 1H9V8", CGSize(width: 10, height: 10), 1.35)
        case .chevron: ("M3 1L7 5L3 9", CGSize(width: 10, height: 10), 1.6)
        case .spinner: ("M9 5A4 4 0 1 1 5 1", CGSize(width: 10, height: 10), 1.35)
        case .running: ("M3 1A2 2 0 1 1 3 5A2 2 0 1 1 3 1Z", CGSize(width: 6, height: 6), nil)
        case .failed: ("M4 .8L7.4 6.4H.6Z", CGSize(width: 8, height: 7), 1.15)
        case .off: ("M3 .75A2.25 2.25 0 1 1 3 5.25A2.25 2.25 0 1 1 3 .75Z", CGSize(width: 6, height: 6), 1.15)
        case .notLoaded: ("M1 2V1H2M5 1H6V2M6 5V6H5M2 6H1V5", CGSize(width: 7, height: 7), 1.15)
        case .attention: ("M20 6L36 34H4ZM20 16V24M20 28.8V29", CGSize(width: 40, height: 40), 2.5)
        case .index:
            (
                "M4 14Q4 11 7 11H33Q36 11 36 14V31Q36 34 33 34H7Q4 34 4 31ZM9 6H31M10 18H16M10 23H29M10 28H23",
                CGSize(width: 40, height: 40), 2.5
            )
        case .hide:
            (
                "M2 2L14 14M6 3.8Q7 3.5 8 3.5Q12 3.5 15 8Q14.4 9.2 13 10.5M10 12.2Q9 12.5 8 12.5Q4 12.5 1 8Q2 6.3 3.6 5",
                CGSize(width: 16, height: 16), 1.6
            )
        case .putBack:
            (
                "M1 8Q4 3.5 8 3.5Q12 3.5 15 8Q12 12.5 8 12.5Q4 12.5 1 8ZM10 8a2 2 0 1 1-4 0a2 2 0 1 1 4 0",
                CGSize(width: 16, height: 16), 1.6
            )
        case .tom:
            (
                "M2 9V5H3V4H5V3H7V2H6V1H9V2H11V1H13V2H15V4H16V7H15V6H13V5H10V6H7V7H5V10H3V9ZM7 8H9V11H7ZM12 7H14V10H12Z"
                    + "M1 12H6V13H9V12H12V11H17V17H16V12H13V13H10V17H8V14H5V13H2V17H1Z"
                    + "M3 15H7V16H3ZM11 14H15V15H11Z",
                CGSize(width: 18, height: 18), nil
            )
        case .cup:
            (
                "M3 3V5H4V3ZM6 3V5H7V3ZM1 7V13H2V14H8V13H9V12H11V8H9V7ZM9 9H10V11H9Z",
                CGSize(width: 11, height: 18), nil
            )
        }
    }

    /// Every icon's outline, parsed and stroked once.
    private static let outlines = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makeOutline()) })

    /// The outline in view box coordinates, stroked if the icon has a stroke width.
    private var outline: Path { Self.outlines[self] ?? makeOutline() }

    private func makeOutline() -> Path {
        let spec = spec
        let path = Path(svg: spec.data)
        guard let stroke = spec.stroke else { return path }
        return path.strokedPath(StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
    }

    /// The icon as a view in the current foreground style, at its design size.
    var view: some View {
        let isFilled = spec.stroke == nil
        return IconShape(outline: outline)
            .fill(style: FillStyle(eoFill: isFilled))
            .frame(width: spec.size.width, height: spec.size.height)
            .accessibilityHidden(true)
    }

    /// The icon as a template image at its design size, which AppKit tints to suit where it is shown.
    ///
    /// - Parameter description: What VoiceOver reads for the image.
    /// - Returns: A resolution-independent image, drawn again at each scale it is shown at.
    func templateImage(description: String) -> NSImage {
        let outline = outline
        let image = NSImage(size: spec.size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(outline.cgPath)
            context.setFillColor(.black)
            context.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    /// A ready-made outline placed at the top left of the frame it is given.
    private struct IconShape: Shape {
        let outline: Path

        func path(in rect: CGRect) -> Path { outline.offsetBy(dx: rect.minX, dy: rect.minY) }
    }
}
