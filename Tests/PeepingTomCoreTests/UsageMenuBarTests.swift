import Foundation
import PeepingTomCore
import Testing

@Suite struct UsageMenuBarTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func limit(
        _ window: UsageLimit.Window, _ scope: String? = nil, used: Double?, left: TimeInterval? = 3_600
    ) -> UsageLimit {
        UsageLimit(
            window: window, scope: scope, usedPercent: used, windowDuration: nil, resetsAt: left.map { now + $0 })
    }

    private func usage(
        _ vendor: UsageVendor, _ limits: [UsageLimit] = [], state: UsageState = .ready
    ) -> VendorUsage {
        VendorUsage(UsageReading(vendor: vendor, state: state, readAt: now, limits: limits))
    }

    private func menuBar(
        _ usage: [UsageVendor: VendorUsage], vendors: Set<UsageVendor> = Set(UsageVendor.allCases)
    ) -> UsageMenuBar? {
        UsageMenuBar(isOn: true, showsNumbers: true, vendors: vendors, usage: usage, now: now)
    }

    @Test func isAbsentWhileAnySwitchIsOff() {
        let all = Set(UsageVendor.allCases)
        #expect(UsageMenuBar(isOn: false, showsNumbers: true, vendors: all, usage: [:], now: now) == nil)
        #expect(UsageMenuBar(isOn: true, showsNumbers: false, vendors: all, usage: [:], now: now) == nil)
        #expect(menuBar([:], vendors: []) == nil)
    }

    @Test func takesTheFullestLimitOfEachWindowAcrossScopes() throws {
        let claude = usage(
            .claude,
            [
                limit(.session, used: 27), limit(.weekly, used: 56), limit(.weekly, "Fable", used: 91.9),
                limit(.session, "Other", used: nil),
            ])
        let entry = try #require(menuBar([.claude: claude], vendors: [.claude])?.vendors.first)
        #expect(entry.session.text == "27%")
        #expect(entry.weekly.text == "91%")
        #expect(entry.weekly.needsAttention)
        #expect(!entry.session.needsAttention)
    }

    @Test func leavesOutLimitsThatHaveStartedAgain() throws {
        let limits = [
            limit(.session, used: 99, left: -1), limit(.weekly, used: 95, left: 0),
            limit(.weekly, "Fable", used: 4, left: 7_200), limit(.weekly, "Other", used: 1, left: nil),
        ]
        let numbers = try #require(menuBar([.claude: usage(.claude, limits)], vendors: [.claude]))
        #expect(numbers.vendors.first?.session.text == "\u{2014}")
        #expect(numbers.vendors.first?.weekly.percent == 4)
        #expect(numbers.nextReset == now + 7_200)
    }

    @Test func ordersVendorsAndShowsUnreadOnesAsUnknown() throws {
        let numbers = try #require(menuBar([.chatGPT: usage(.chatGPT, state: .signedOut)]))
        #expect(numbers.vendors.map(\.vendor) == [.claude, .antigravity, .chatGPT])
        #expect(numbers.vendors.allSatisfy { $0.session.percent == nil && $0.weekly.percent == nil })
        #expect(numbers.nextReset == nil)
    }

    @Test func keepsTheLastNumbersWhenACheckFails() {
        var claude = usage(.claude, [limit(.session, used: 12)])
        claude.update(with: UsageReading(vendor: .claude, state: .notAnswering, readAt: now))
        #expect(menuBar([.claude: claude], vendors: [.claude])?.vendors.first?.session.percent == 12)
        claude.update(with: UsageReading(vendor: .claude, state: .signedOut, readAt: now))
        #expect(menuBar([.claude: claude], vendors: [.claude])?.vendors.first?.session.percent == nil)
    }

    @Test func tellsVoiceOverEveryNumber() {
        let numbers = menuBar([.claude: usage(.claude, [limit(.session, used: 0)])], vendors: [.claude])
        #expect(numbers?.accessibilityLabel == "Peeping Tom. Claude: 5-hour 0%, weekly unknown")
    }
}
