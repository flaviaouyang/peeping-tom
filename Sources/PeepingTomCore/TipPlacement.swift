import Foundation

/// Where a row's tip goes: just below the row, or just above it when it would run past the list's bottom. A tip
/// too tall for either side takes the roomier side, cut to fit, so it never leaves the list.
public struct TipPlacement: Equatable, Sendable {
    /// The tip's top edge, in the list's coordinates.
    public var top: CGFloat
    /// The height the tip may take; less than it asked for when cut to fit.
    public var height: CGFloat

    /// Places a tip beside a row.
    ///
    /// - Parameters:
    ///   - row: The row's top and bottom, in the list's coordinates, where the list's top is 0.
    ///   - height: The tip's full height.
    ///   - bottom: The list's bottom edge, in the same coordinates.
    ///   - gap: Space between the row and the tip.
    public init(row: ClosedRange<CGFloat>, height: CGFloat, bottom: CGFloat, gap: CGFloat = 3) {
        // One more point of room than the gap below, as in the approved study.
        let below = bottom - row.upperBound - gap - 1
        let above = row.lowerBound - gap
        if height < below || (height > above && below >= above) {
            top = row.upperBound + gap
            self.height = min(height, max(below, 0))
        } else {
            self.height = min(height, max(above, 0))
            top = row.lowerBound - gap - self.height
        }
    }
}
