import CoreGraphics
import Foundation

/// One drawing step of a path, in the path's own coordinates (y grows downwards, as in SVG).
public enum PathElement: Equatable, Sendable {
    /// Starts a subpath at a point.
    case move(to: CGPoint)
    /// A straight line to a point.
    case line(to: CGPoint)
    /// A quadratic Bézier to a point, with one control point.
    case quadCurve(to: CGPoint, control: CGPoint)
    /// A cubic Bézier to a point, with two control points.
    case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)
    /// A line back to the subpath's start, closing it.
    case closeSubpath
}

/// Reads SVG path data: `M`, `L`, `H`, `V`, `Q`, `C`, `A` and `Z`, absolute and relative, with implicit repeats.
/// Arcs become cubic Béziers of at most a quarter turn each, so any drawing API can render the result.
public enum PathData {
    /// Parses path data.
    ///
    /// - Parameter data: The `d` attribute, such as `"M9 5A4 4 0 1 1 1 5A4 4 0 1 1 9 5M8 8L11 11"`.
    /// - Returns: The drawing steps, or `nil` if the data uses another command (such as `S` or `T`), doesn't start
    ///   with a move, or has a malformed or missing number.
    ///
    /// Numbers after a command's arguments repeat the command, and pairs after a move are lines, as in SVG.
    public static func elements(_ data: String) -> [PathElement]? {
        var elements: [PathElement] = []
        var scanner = Scanner(data)
        var current = CGPoint.zero
        var start = CGPoint.zero
        var command: UInt8?
        // A command letter was read and its first arguments haven't been yet.
        var awaiting = false
        while scanner.skipSeparators() {
            if let letter = scanner.letter() {
                guard !awaiting else { return nil }
                command = letter
                guard letter == UInt8(ascii: "Z") || letter == UInt8(ascii: "z") else {
                    awaiting = true
                    continue
                }
                guard !elements.isEmpty else { return nil }
                elements.append(.closeSubpath)
                current = start
                command = nil
                continue
            }
            guard let letter = command else { return nil }
            awaiting = false
            let relative = letter >= UInt8(ascii: "a")
            let origin = relative ? current : .zero
            func point() -> CGPoint? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            let upper = relative ? letter - 32 : letter
            if elements.isEmpty, upper != UInt8(ascii: "M") { return nil }
            switch upper {
            case UInt8(ascii: "M"):
                guard let end = point() else { return nil }
                elements.append(.move(to: end))
                (current, start) = (end, end)
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
            case UInt8(ascii: "L"):
                guard let end = point() else { return nil }
                elements.append(.line(to: end))
                current = end
            case UInt8(ascii: "H"), UInt8(ascii: "V"):
                guard let value = scanner.number() else { return nil }
                if upper == UInt8(ascii: "H") {
                    current.x = origin.x + value
                } else {
                    current.y = origin.y + value
                }
                elements.append(.line(to: current))
            case UInt8(ascii: "Q"):
                guard let control = point(), let end = point() else { return nil }
                elements.append(.quadCurve(to: end, control: control))
                current = end
            case UInt8(ascii: "C"):
                guard let control1 = point(), let control2 = point(), let end = point() else { return nil }
                elements.append(.curve(to: end, control1: control1, control2: control2))
                current = end
            case UInt8(ascii: "A"):
                guard let radiusX = scanner.number(), let radiusY = scanner.number(),
                    let rotation = scanner.number(), let largeArc = scanner.flag(), let sweep = scanner.flag(),
                    let end = point()
                else { return nil }
                elements += arc(
                    from: current, to: end, radii: CGSize(width: radiusX, height: radiusY), rotation: rotation,
                    largeArc: largeArc, sweep: sweep)
                current = end
            default:
                return nil
            }
        }
        return scanner.isMalformed || awaiting ? nil : elements
    }

    /// An elliptical arc as cubic Béziers, converted from SVG's endpoint form to its centre form
    /// (SVG 1.1, appendix F.6.5 and F.6.6).
    ///
    /// - Parameters:
    ///   - start: Where the arc begins.
    ///   - end: Where it ends.
    ///   - radii: The ellipse's radii; scaled up if too small to reach the end.
    ///   - rotation: The ellipse's x axis rotation, in degrees.
    ///   - largeArc: Whether to take the arc of more than 180 degrees.
    ///   - sweep: Whether to go in the direction of increasing angle (clockwise on screen).
    /// - Returns: Up to four curves, none longer than a quarter turn; a line if a radius is zero; nothing if the
    ///   arc starts where it ends.
    static func arc(
        from start: CGPoint, to end: CGPoint, radii: CGSize, rotation: Double, largeArc: Bool, sweep: Bool
    ) -> [PathElement] {
        guard start != end else { return [] }
        var (rx, ry) = (abs(radii.width), abs(radii.height))
        guard rx > 0, ry > 0 else { return [.line(to: end)] }
        let phi = rotation * .pi / 180
        let (cosPhi, sinPhi) = (cos(phi), sin(phi))
        let (halfDX, halfDY) = ((start.x - end.x) / 2, (start.y - end.y) / 2)
        let x1 = cosPhi * halfDX + sinPhi * halfDY
        let y1 = -sinPhi * halfDX + cosPhi * halfDY
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= lambda.squareRoot()
            ry *= lambda.squareRoot()
        }
        // Zero for a half turn, and sometimes a hair below from rounding; clamp so it never becomes NaN.
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let coefficient = (largeArc == sweep ? -1 : 1) * max(0, numerator / denominator).squareRoot()
        let centreX1 = coefficient * rx * y1 / ry
        let centreY1 = -coefficient * ry * x1 / rx
        let centre = CGPoint(
            x: cosPhi * centreX1 - sinPhi * centreY1 + (start.x + end.x) / 2,
            y: sinPhi * centreX1 + cosPhi * centreY1 + (start.y + end.y) / 2)
        let startAngle = atan2((y1 - centreY1) / ry, (x1 - centreX1) / rx)
        var turn = atan2((-y1 - centreY1) / ry, (-x1 - centreX1) / rx) - startAngle
        if sweep, turn < 0 { turn += 2 * .pi }
        if !sweep, turn > 0 { turn -= 2 * .pi }

        func point(_ angle: Double) -> CGPoint {
            let (x, y) = (rx * cos(angle), ry * sin(angle))
            return CGPoint(x: centre.x + cosPhi * x - sinPhi * y, y: centre.y + sinPhi * x + cosPhi * y)
        }
        func tangent(_ angle: Double) -> CGPoint {
            let (x, y) = (-rx * sin(angle), ry * cos(angle))
            return CGPoint(x: cosPhi * x - sinPhi * y, y: sinPhi * x + cosPhi * y)
        }
        let count = max(1, Int((abs(turn) / (.pi / 2) - 1e-9).rounded(.up)))
        let step = turn / Double(count)
        let handle = 4 / 3 * tan(step / 4)
        return (0..<count).map { index in
            let (from, to) = (startAngle + Double(index) * step, startAngle + Double(index + 1) * step)
            let (p0, p3) = (point(from), index == count - 1 ? end : point(to))
            let (d0, d3) = (tangent(from), tangent(to))
            return .curve(
                to: p3, control1: CGPoint(x: p0.x + handle * d0.x, y: p0.y + handle * d0.y),
                control2: CGPoint(x: p3.x - handle * d3.x, y: p3.y - handle * d3.y))
        }
    }

    /// Reads command letters, numbers ("2.1-1" is two numbers, and so is ".6.9") and arc flags ("11" is two).
    private struct Scanner {
        private let bytes: [UInt8]
        private var index = 0
        /// Set when a number or flag was expected and not found.
        private(set) var isMalformed = false

        init(_ text: String) { bytes = Array(text.utf8) }

        /// Skips spaces, commas and line breaks.
        ///
        /// - Returns: Whether anything is left to read.
        mutating func skipSeparators() -> Bool {
            while index < bytes.count, [0x20, 0x2C, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
            return index < bytes.count && !isMalformed
        }

        /// The command letter at the cursor, consumed, or `nil` if the cursor is on something else.
        mutating func letter() -> UInt8? {
            let byte = bytes[index]
            guard (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) else { return nil }
            index += 1
            return byte
        }

        mutating func number() -> Double? {
            guard skipSeparators() else { return fail() }
            let begin = index
            if bytes[index] == 0x2B || bytes[index] == 0x2D { index += 1 }
            var digits = digitRun()
            if index < bytes.count, bytes[index] == 0x2E {
                index += 1
                digits += digitRun()
            }
            guard digits > 0 else { return fail() }
            if index < bytes.count, bytes[index] == 0x65 || bytes[index] == 0x45 {
                index += 1
                if index < bytes.count, bytes[index] == 0x2B || bytes[index] == 0x2D { index += 1 }
                guard digitRun() > 0 else { return fail() }
            }
            return Double(String(decoding: bytes[begin..<index], as: UTF8.self)) ?? fail()
        }

        mutating func flag() -> Bool? {
            guard skipSeparators(), bytes[index] == 0x30 || bytes[index] == 0x31 else { return fail() }
            index += 1
            return bytes[index - 1] == 0x31
        }

        private mutating func digitRun() -> Int {
            let begin = index
            while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
            return index - begin
        }

        private mutating func fail<T>() -> T? {
            isMalformed = true
            return nil
        }
    }
}
