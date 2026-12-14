import Foundation

/// The smallest scroll that shows a row whole: clear of the top edge and of the fade at the bottom edge.
public struct RowReveal: Equatable, Sendable {
    /// Height of the fade over the bottom of the list.
    public var fade: CGFloat
    /// Space kept between the row and the top edge, and between the row and the fade.
    public var clearance: CGFloat

    /// Creates the rule.
    ///
    /// - Parameters:
    ///   - fade: Height of the fade over the bottom of the list.
    ///   - clearance: Space kept between the row and the top edge or the fade.
    public init(fade: CGFloat, clearance: CGFloat = 8) {
        self.fade = fade
        self.clearance = clearance
    }

    /// The content offset that shows a row whole, or `nil` when it already shows.
    ///
    /// The first row always scrolls to the very top, so its section title shows too.
    ///
    /// - Parameters:
    ///   - row: The row's top and bottom, in content coordinates.
    ///   - isFirst: Whether it is the list's first row.
    ///   - offset: The current content offset.
    ///   - viewport: Height of the visible part of the list.
    ///   - content: Height of the whole list.
    /// - Returns: The new offset, kept within the content.
    public func offset(
        for row: ClosedRange<CGFloat>, isFirst: Bool, offset: CGFloat, viewport: CGFloat, content: CGFloat
    ) -> CGFloat? {
        let lowest = offset + viewport - fade - clearance
        let highest = offset + clearance
        let target: CGFloat
        if isFirst {
            target = 0
        } else if row.upperBound > lowest {
            target = offset + row.upperBound - lowest
        } else if row.lowerBound < highest {
            target = offset - (highest - row.lowerBound)
        } else {
            return nil
        }
        let clamped = min(max(target, 0), max(content - viewport, 0))
        return clamped == offset ? nil : clamped
    }
}
