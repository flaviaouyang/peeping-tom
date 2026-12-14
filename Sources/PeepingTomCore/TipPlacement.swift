import Foundation

/// Where a row's tip goes: just below the row, or just above it when it would run past the list's bottom.
public enum TipPlacement {
    /// The tip's top edge.
    ///
    /// - Parameters:
    ///   - row: The row's top and bottom, in the list's coordinates.
    ///   - height: The tip's height.
    ///   - bottom: The list's bottom edge, in the same coordinates.
    ///   - gap: Space between the row and the tip.
    /// - Returns: The tip's top edge, in the list's coordinates.
    public static func top(for row: ClosedRange<CGFloat>, height: CGFloat, bottom: CGFloat, gap: CGFloat = 3)
        -> CGFloat
    {
        // One more point of room than the gap below, as in the approved study.
        row.upperBound + height + gap + 1 < bottom ? row.upperBound + gap : row.lowerBound - height - gap
    }
}
