import CoreGraphics
import Foundation

/// Reads the straight-line subset of SVG path data (`M`, `L`, `H`, `V`, `Z`, absolute and relative), which is
/// all the pixel art and line icons from the design use.
public enum PathData {
    /// One run of connected points.
    public struct Subpath: Equatable, Sendable {
        /// The points in order, starting at the move.
        public var points: [CGPoint]
        /// Whether the path closes back to its first point.
        public var isClosed: Bool
    }

    /// Parses path data.
    ///
    /// - Parameter data: The `d` attribute, such as `"M1 9L9 1M2 1H9V8"`.
    /// - Returns: The subpaths, or `nil` if the data uses a curve, an arc or a malformed number.
    ///
    /// Repeated coordinates after a command repeat it, and pairs after a move are lines, as in SVG.
    public static func subpaths(_ data: String) -> [Subpath]? {
        var subpaths: [Subpath] = []
        var current = CGPoint.zero
        var command: Character?
        var scanner = Tokens(data)
        while let token = scanner.next() {
            switch token {
            case .command(let letter):
                guard "MmLlHhVvZz".contains(letter) else { return nil }
                command = letter
                if letter == "Z" || letter == "z" {
                    guard !subpaths.isEmpty else { return nil }
                    subpaths[subpaths.count - 1].isClosed = true
                    current = subpaths[subpaths.count - 1].points[0]
                }
            case .number(let first):
                guard let letter = command else { return nil }
                let relative = letter.isLowercase
                let origin = relative ? current : .zero
                switch letter.uppercased() {
                case "M", "L":
                    guard case .number(let second)? = scanner.next() else { return nil }
                    current = CGPoint(x: origin.x + first, y: origin.y + second)
                    if letter.uppercased() == "M" {
                        subpaths.append(Subpath(points: [current], isClosed: false))
                        command = relative ? "l" : "L"
                    } else {
                        guard !subpaths.isEmpty else { return nil }
                        subpaths[subpaths.count - 1].points.append(current)
                    }
                case "H", "V":
                    guard !subpaths.isEmpty else { return nil }
                    if letter.uppercased() == "H" {
                        current.x = origin.x + first
                    } else {
                        current.y = origin.y + first
                    }
                    subpaths[subpaths.count - 1].points.append(current)
                default:
                    return nil
                }
            }
        }
        return subpaths
    }

    private enum Token {
        case command(Character)
        case number(CGFloat)
    }

    /// Splits path data into command letters and numbers; "2.1-1" is two numbers and so is ".6.9".
    private struct Tokens {
        private let characters: [Character]
        private var index = 0

        init(_ text: String) { characters = Array(text) }

        mutating func next() -> Token? {
            while index < characters.count,
                characters[index] == " " || characters[index] == ","
                    || characters[index].isNewline || characters[index] == "\t"
            {
                index += 1
            }
            guard index < characters.count else { return nil }
            let character = characters[index]
            if character.isLetter {
                index += 1
                return .command(character)
            }
            var text = ""
            var seenDot = false
            if character == "-" || character == "+" {
                text.append(character)
                index += 1
            }
            while index < characters.count {
                let digit = characters[index]
                if digit.isASCII, digit.isNumber {
                    text.append(digit)
                } else if digit == ".", !seenDot {
                    seenDot = true
                    text.append(digit)
                } else {
                    break
                }
                index += 1
            }
            guard let value = Double(text) else {
                index = characters.count
                return .command("!")
            }
            return .number(CGFloat(value))
        }
    }
}
