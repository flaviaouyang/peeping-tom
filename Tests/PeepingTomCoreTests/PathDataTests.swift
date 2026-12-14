import CoreGraphics
import Testing

@testable import PeepingTomCore

@Suite struct PathDataTests {
    @Test func readsAbsoluteMovesLinesAndAxisSteps() {
        #expect(
            PathData.elements("M1 9L9 1M2 1H9V8") == [
                .move(to: CGPoint(x: 1, y: 9)), .line(to: CGPoint(x: 9, y: 1)), .move(to: CGPoint(x: 2, y: 1)),
                .line(to: CGPoint(x: 9, y: 1)), .line(to: CGPoint(x: 9, y: 8)),
            ])
    }

    @Test func relativeCommandsRepeatAndPackedNumbersSplit() {
        let elements = PathData.elements("M8 2h4l.6 2.3 2.1-1v-.5Z")
        let expected: [(CGFloat, CGFloat)] = [(8, 2), (12, 2), (12.6, 4.3), (14.7, 3.3), (14.7, 2.8)]
        #expect(elements?.count == expected.count + 1)
        #expect(elements?.last == .closeSubpath)
        for (point, (x, y)) in zip(elements?.compactMap(Self.end) ?? [], expected) {
            #expect(Self.near(point, CGPoint(x: x, y: y)))
        }
    }

    @Test func pairsAfterAMoveAreLines() {
        #expect(
            PathData.elements("M0 0 4 0 4 4") == [
                .move(to: .zero), .line(to: CGPoint(x: 4, y: 0)), .line(to: CGPoint(x: 4, y: 4)),
            ])
        #expect(PathData.elements("m1 1 2 0")?.last == .line(to: CGPoint(x: 3, y: 1)))
    }

    @Test func drawingAfterACloseStartsFromTheSubpathsStart() {
        #expect(PathData.elements("M1 1H5V5ZL0 9")?.last == .line(to: CGPoint(x: 0, y: 9)))
        #expect(PathData.elements("M1 1H5V5zl2 0")?.last == .line(to: CGPoint(x: 3, y: 1)))
    }

    @Test func quadraticCornersKeepTheirControlPoints() {
        // An index card's rounded corner, then its top edge.
        #expect(
            PathData.elements("M4 14Q4 11 7 11H33") == [
                .move(to: CGPoint(x: 4, y: 14)), .quadCurve(to: CGPoint(x: 7, y: 11), control: CGPoint(x: 4, y: 11)),
                .line(to: CGPoint(x: 33, y: 11)),
            ])
        #expect(
            PathData.elements("M10 10q0-3 3-3t1 1") == nil,
            "smooth curves are not supported")
        #expect(
            PathData.elements("M10 10q0-3 3-3 3 0 3 3")?.last
                == .quadCurve(to: CGPoint(x: 16, y: 10), control: CGPoint(x: 16, y: 7)))
    }

    @Test func cubicsReadAbsoluteAndRelative() {
        let absolute = PathData.elements("M0 0C1 2 3 4 5 6")
        let relative = PathData.elements("M0 0c1 2 3 4 5 6")
        #expect(absolute == relative)
        #expect(
            absolute?.last
                == .curve(to: CGPoint(x: 5, y: 6), control1: CGPoint(x: 1, y: 2), control2: CGPoint(x: 3, y: 4)))
    }

    @Test func twoHalfArcsMakeAFullCircle() throws {
        let elements = try #require(PathData.elements("M9 5A4 4 0 1 1 1 5A4 4 0 1 1 9 5"))
        #expect(elements.first == .move(to: CGPoint(x: 9, y: 5)))
        // Each half turn is two quarter-turn curves.
        #expect(elements.count == 5)
        for point in Self.samples(elements) {
            #expect(abs(hypot(point.x - 5, point.y - 5) - 4) < 0.01, "\(point) is off the circle")
        }
        #expect(Self.end(elements[4]) == CGPoint(x: 9, y: 5))
    }

    @Test func sweepFlagSetsTheDirection() throws {
        // Clockwise on screen from the right, the long way round to the top: down, left, then up.
        let clockwise = try #require(PathData.elements("M9 5A4 4 0 1 1 5 1"))
        let ends = clockwise.compactMap(Self.end)
        #expect(ends.count == 4)
        #expect(Self.near(ends[1], CGPoint(x: 5, y: 9)) && Self.near(ends[2], CGPoint(x: 1, y: 5)))
        #expect(ends[3] == CGPoint(x: 5, y: 1))
        // The short way, anticlockwise, is a single quarter turn.
        let short = try #require(PathData.elements("M9 5A4 4 0 0 0 5 1"))
        #expect(short.count == 2)
        for point in Self.samples(short) {
            #expect(point.x >= 5 - 1e-9 && point.y <= 5 + 1e-9)
        }
    }

    @Test func relativeArcsAndPackedFlags() throws {
        // The settings icon's knob: a half circle to the left of (8, 5), then back.
        let spaced = try #require(PathData.elements("M8 5a2 2 0 1 1-4 0a2 2 0 1 1 4 0"))
        #expect(PathData.elements("M8 5a2 2 0 11-4 0a2 2 0 114 0") == spaced)
        #expect(Self.end(spaced[2]).map { Self.near($0, CGPoint(x: 4, y: 5)) } == true)
        for point in Self.samples(spaced) {
            #expect(abs(hypot(point.x - 6, point.y - 5) - 2) < 0.01)
        }
    }

    @Test func degenerateArcs() {
        #expect(
            PathData.elements("M1 1A0 3 0 0 1 5 5") == [.move(to: CGPoint(x: 1, y: 1)), .line(to: CGPoint(x: 5, y: 5))])
        #expect(PathData.elements("M1 1A2 2 0 0 1 1 1") == [.move(to: CGPoint(x: 1, y: 1))])
        // Radii too small to reach are scaled up: a half circle of radius 5.
        let scaled = PathData.elements("M0 0A1 1 0 0 1 10 0") ?? []
        for point in Self.samples(scaled) {
            #expect(abs(hypot(point.x - 5, point.y) - 5) < 0.01)
        }
    }

    @Test(arguments: ["L1 1", "M0", "M1 x2", "M0 0L", "M0 0 X 1", "M1 1Z 2", "Z", "M0 0A1 1 0 2 1 3 3", "M0 0S1 1 2 2"])
    func rejectsWhatItCannotDraw(data: String) {
        #expect(PathData.elements(data) == nil)
    }

    private static func end(_ element: PathElement) -> CGPoint? {
        switch element {
        case .move(let point), .line(let point): point
        case .quadCurve(let point, _), .curve(let point, _, _): point
        case .closeSubpath: nil
        }
    }

    private static func near(_ first: CGPoint, _ second: CGPoint) -> Bool {
        abs(first.x - second.x) < 1e-6 && abs(first.y - second.y) < 1e-6
    }

    /// Points along every cubic, at ten steps each.
    private static func samples(_ elements: [PathElement]) -> [CGPoint] {
        var previous = CGPoint.zero
        var points: [CGPoint] = []
        for element in elements {
            if case .curve(let end, let control1, let control2) = element {
                for step in 0...10 {
                    let t = Double(step) / 10
                    let u = 1 - t
                    let weights = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    points.append(
                        CGPoint(
                            x: weights.0 * previous.x + weights.1 * control1.x + weights.2 * control2.x + weights.3
                                * end.x,
                            y: weights.0 * previous.y + weights.1 * control1.y + weights.2 * control2.y + weights.3
                                * end.y))
                }
            }
            previous = end(element) ?? previous
        }
        return points
    }
}
