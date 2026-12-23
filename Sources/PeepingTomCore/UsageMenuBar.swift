import Foundation

/// The usage numbers in the menu bar: for each vendor that is on, its fullest short limit and its fullest week.
public struct UsageMenuBar: Equatable, Sendable {
    /// One of the two numbers.
    public struct Figure: Equatable, Sendable {
        /// How much is used in whole percent, or nil when unknown.
        public var percent: Int?

        /// Creates a figure.
        ///
        /// - Parameter percent: How much is used, or nil when unknown.
        public init(percent: Int?) {
            self.percent = percent
        }

        /// The number as shown: "27%", or an en dash when unknown.
        public var text: String { percent.map { "\($0)%" } ?? "\u{2013}" }

        /// Whether it is nearly used up.
        public var needsAttention: Bool { (percent ?? 0) >= UsageLimit.attentionPercent }
    }

    /// One vendor's numbers.
    public struct Vendor: Equatable, Sendable {
        /// Whose they are.
        public var vendor: UsageVendor
        /// The fullest limit of a few hours.
        public var session: Figure
        /// The fullest weekly limit.
        public var weekly: Figure
    }

    /// The vendors that are on, in the order shown.
    public var vendors: [Vendor]
    /// When the next limit shown starts again, which changes the numbers, or nil.
    public var nextReset: Date?

    /// Picks the numbers to show. Limits that have started again since they were read are left out. A vendor whose
    /// last check failed keeps the numbers of the last one that worked, as the Usage page does.
    ///
    /// - Parameters:
    ///   - isOn: Whether Usage is on.
    ///   - showsNumbers: Whether the menu bar should show numbers.
    ///   - vendors: The vendors that are on.
    ///   - usage: What is known of each.
    ///   - now: The current time.
    /// - Returns: Nil when the menu bar shows no numbers: Usage, its numbers or every vendor is off.
    public init?(
        isOn: Bool, showsNumbers: Bool, vendors: Set<UsageVendor>, usage: [UsageVendor: VendorUsage], now: Date
    ) {
        guard isOn, showsNumbers, !vendors.isEmpty else { return nil }
        var resets: [Date] = []
        self.vendors = UsageVendor.allCases.filter(vendors.contains).map { vendor in
            let limits = (usage[vendor]?.shown?.limits ?? []).filter { !$0.hasReset(at: now) }
            resets += limits.compactMap(\.resetsAt)
            func fullest(_ window: UsageLimit.Window) -> Figure {
                Figure(percent: limits.filter { $0.window == window }.compactMap(\.wholePercent).max())
            }
            return Vendor(vendor: vendor, session: fullest(.session), weekly: fullest(.weekly))
        }
        nextReset = resets.min()
    }

    /// What VoiceOver reads for the status item.
    public var accessibilityLabel: String {
        let parts = vendors.map { entry in
            let session = entry.session.percent.map { "\($0)%" } ?? "unknown"
            let weekly = entry.weekly.percent.map { "\($0)%" } ?? "unknown"
            return "\(UsageText.name(entry.vendor)): 5-hour \(session), weekly \(weekly)"
        }
        return (["Peeping Tom"] + parts).joined(separator: ". ")
    }
}
