import PeepingTomCore
import SwiftUI

/// A shape drawn from SVG path data in a view box, scaled to fill the frame it is given.
struct PathShape: Shape {
    let data: String
    let viewBox: CGRect

    func path(in rect: CGRect) -> Path {
        let scale = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / viewBox.width, y: rect.height / viewBox.height)
            .translatedBy(x: -viewBox.minX, y: -viewBox.minY)
        return Path(svg: data).applying(scale)
    }
}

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

/// The design's line icons, drawn at their size in points with their stroke widths.
enum LineIcon {
    case gear, calendar, copy, arrow

    private var spec: (data: String, box: CGFloat, size: CGSize, stroke: CGFloat) {
        switch self {
        case .gear:
            (
                "M8 2h4l.6 2.3 2 .9 2.1-1 2 3.5-1.9 1.6v1.6l1.9 1.5-2 3.4-2.2-1-1.9 1L12 18H8l-.6-2.2-2-1-2 1-2-3.4"
                    + " 1.9-1.5V9.3L1.4 7.7l2-3.5 2 1 2-.9Z", 20, CGSize(width: 16, height: 16), 1.5
            )
        case .calendar: ("M1 3H13V13H1ZM1 6H13M4 1V5M10 1V5", 14, CGSize(width: 14, height: 14), 1.3)
        case .copy: ("M3.5 3.5H10.5V11.5H3.5ZM2 8H.5V.5H7V2", 11, CGSize(width: 11, height: 12), 1)
        case .arrow: ("M1 9L9 1M2 1H9V8", 10, CGSize(width: 10, height: 10), 1.3)
        }
    }

    /// The icon as a view in the current foreground style.
    var view: some View {
        let spec = spec
        let height = self == .copy ? 12.0 : spec.box
        let scale = spec.size.width / spec.box
        return PathShape(data: spec.data, viewBox: CGRect(x: 0, y: 0, width: spec.box, height: height))
            .stroke(style: StrokeStyle(lineWidth: spec.stroke * scale))
            .frame(width: spec.size.width, height: spec.size.height)
            .overlay {
                if self == .gear {
                    Circle().stroke(lineWidth: spec.stroke * scale).frame(width: 6 * scale, height: 6 * scale)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The design's pixel icons: whole-pixel rectangles on a small grid, some faded.
enum PixelIcon {
    case glass, clear, back, spinner

    private var spec: (grid: CGFloat, size: CGFloat, rects: [(CGFloat, CGFloat, CGFloat, CGFloat, Double)]) {
        switch self {
        case .glass:
            (
                6, 12,
                [(1, 0, 2, 1, 1), (0, 1, 1, 2, 1), (3, 1, 1, 2, 1), (1, 3, 2, 1, 1), (4, 4, 1, 1, 1), (5, 5, 1, 1, 1)]
            )
        case .clear:
            (
                5, 10,
                [
                    (0, 0, 1, 1, 1), (4, 0, 1, 1, 1), (1, 1, 1, 1, 1), (3, 1, 1, 1, 1), (2, 2, 1, 1, 1),
                    (1, 3, 1, 1, 1),
                    (3, 3, 1, 1, 1), (0, 4, 1, 1, 1), (4, 4, 1, 1, 1),
                ]
            )
        case .back: (6, 12, [(3, 0, 1, 1, 1), (2, 1, 1, 1, 1), (1, 2, 1, 2, 1), (2, 4, 1, 1, 1), (3, 5, 1, 1, 1)])
        case .spinner: (5, 10, [(1, 0, 3, 1, 1), (4, 1, 1, 2, 1), (0, 1, 1, 1, 0.4), (1, 4, 2, 1, 0.6)])
        }
    }

    /// The icon as a view in the current foreground style.
    var view: some View {
        let spec = spec
        let unit = spec.size / spec.grid
        return ZStack(alignment: .topLeading) {
            ForEach(Array(spec.rects.enumerated()), id: \.offset) { _, rect in
                Rectangle()
                    .frame(width: rect.2 * unit, height: rect.3 * unit)
                    .opacity(rect.4)
                    .offset(x: rect.0 * unit, y: rect.1 * unit)
            }
        }
        .frame(width: spec.size, height: spec.size, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
