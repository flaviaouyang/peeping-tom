import Foundation

/// How the last 24 hours are drawn: one bar per hour on a common scale, and the times under them.
public struct DiskChart: Equatable, Sendable {
    /// One hour's bar.
    public struct Bar: Equatable, Sendable {
        /// Height as a fraction of the chart.
        public var height: Double
        /// Whether the hour reached the whole disk's hourly limit.
        public var isOver: Bool
    }

    /// A time under the chart.
    public struct Tick: Equatable, Sendable {
        /// Where it falls, as a fraction of the chart's width.
        public var position: Double
        /// The time: "15:00" or "3:00PM".
        public var label: String
    }

    /// Where the limit line's label fits without a bar behind it.
    public enum LabelSide: Equatable, Sendable { case leading, trailing }

    /// The bars, oldest first.
    public var bars: [Bar]
    /// Height of the hourly limit as a fraction of the chart, or nil when no hour reached it.
    public var limitHeight: Double?
    /// The runs of bars below the limit, by index, where its line is drawn; an hour that reached it interrupts the line.
    public var limitSpans: [Range<Int>]
    /// Where the limit's label goes, or nil when tall bars leave no room or there is no limit line.
    public var labelSide: LabelSide?
    /// Four whole hours, six hours apart.
    public var ticks: [Tick]

    /// How many bars the limit's label can cover at the smallest width.
    private static let labelBars = 10
    private static let hour: TimeInterval = 3_600

    /// Lays out the chart of a summary.
    ///
    /// - Parameters:
    ///   - summary: The day.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read.
    public init(_ summary: DiskSummary, calendar: Calendar, style: ClockStyle) {
        let limit = DiskLimit.diskHour.bytes
        let peak = Double(max(summary.hours.map(\.bytes).max() ?? 0, 1))
        let bars = summary.hours.map { Bar(height: Double($0.bytes) / peak, isOver: $0.bytes >= limit) }
        self.bars = bars
        limitSpans = []

        if bars.contains(where: \.isOver) {
            let line = Double(limit) / peak
            limitHeight = line
            limitSpans = bars.indices.split { bars[$0].isOver }.map { $0.startIndex..<$0.endIndex }
            // The label hangs just under the line, over the upper half of what is below it.
            let isClear = { (bars: ArraySlice<Bar>) in bars.allSatisfy { $0.height < line / 2 } }
            // A last bar over the limit is left out: the line stops before it, and so does the label.
            let beforeLast = bars.dropLast(bars.last?.isOver == true ? 1 : 0)
            labelSide =
                isClear(bars.prefix(Self.labelBars))
                ? .leading : isClear(beforeLast.suffix(Self.labelBars)) ? .trailing : nil
        }

        guard let start = summary.hours.first?.start else {
            ticks = []
            return
        }
        let past = calendar.dateComponents([.minute, .second, .nanosecond], from: start)
        let intoHour =
            Double((past.minute ?? 0) * 60 + (past.second ?? 0)) + Double(past.nanosecond ?? 0) / 1e9
        let first = intoHour == 0 ? 0 : Self.hour - intoHour
        ticks = (0..<4).map { index in
            let offset = first + Double(index) * 6 * Self.hour
            return Tick(
                position: offset / DiskHistory.span,
                label: DiskText.time(start + offset, calendar: calendar, style: style))
        }
    }

    /// How many blocks of a meter are filled: any part of a block fills it, but only a reached limit fills them all.
    ///
    /// - Parameters:
    ///   - bytes: The amount.
    ///   - limit: The limit the meter is full at.
    ///   - count: How many blocks the meter has, each twice as wide as the space after it.
    /// - Returns: The number of filled blocks.
    public static func filledBlocks(_ bytes: UInt64, limit: DiskLimit, count: Int) -> Int {
        guard count > 0 else { return 0 }
        guard bytes < limit.bytes else { return count }
        // The meter ends with a block, not a space, so it is a third of a block's pitch short of `count` of them.
        let filled = Double(bytes) / Double(limit.bytes) * (Double(count) - 1 / 3)
        return max(0, min(count - 1, Int(filled.rounded(.up))))
    }
}
