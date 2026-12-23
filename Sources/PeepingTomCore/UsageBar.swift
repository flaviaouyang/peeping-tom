/// How a limit's bar of pixel blocks is drawn. Each block is twice as wide as the space after it, and the bar ends with
/// a block, so it is a third of a block's pitch short of its number of blocks.
public enum UsageBar {
    /// How many blocks are filled, to the nearest block; only a limit used up fills them all.
    ///
    /// - Parameters:
    ///   - percent: How much is used, from 0 to 100.
    ///   - count: How many blocks the bar has.
    /// - Returns: The number of filled blocks.
    public static func filledBlocks(percent: Double, count: Int) -> Int {
        guard count > 0, percent > 0 else { return 0 }
        guard percent < 100 else { return count }
        return min(count - 1, Int((percent / 100 * width(count)).rounded()))
    }

    /// The block the pace mark sits under: where the bar would end if the limit were used evenly over its window.
    ///
    /// - Parameters:
    ///   - elapsed: How much of the window has gone by, from 0 to 1.
    ///   - count: How many blocks the bar has.
    /// - Returns: The block's index, or nil for a bar without blocks.
    public static func paceBlock(elapsed: Double, count: Int) -> Int? {
        guard count > 0 else { return nil }
        return min(count - 1, Int(min(max(elapsed, 0), 1) * width(count)))
    }

    /// The bar's width in blocks and the spaces between them.
    private static func width(_ count: Int) -> Double { Double(count) - 1 / 3 }
}
