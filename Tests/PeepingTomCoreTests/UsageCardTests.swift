import Foundation
import Testing

@testable import PeepingTomCore

private let now = date("2026-12-22T08:52:00Z")
private let utc = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

private func limit(
    _ window: UsageLimit.Window, _ scope: String? = nil, used: Double? = 10, left: TimeInterval? = 3_600
) -> UsageLimit {
    UsageLimit(
        window: window, scope: scope, usedPercent: used, windowDuration: window == .session ? 18_000 : 604_800,
        resetsAt: left.map { now + $0 })
}

private func reading(
    _ vendor: UsageVendor, _ state: UsageState = .ready, readAt: Date = now, plan: String? = nil,
    limits: [UsageLimit] = [], resets: LimitResets? = nil, tokens: TokenHistory? = nil
) -> UsageReading {
    UsageReading(
        vendor: vendor, state: state, readAt: readAt, plan: plan, limits: limits, resets: resets, tokens: tokens)
}

private func card(_ readings: UsageReading..., clock: ClockStyle = .twentyFourHour) -> UsageCard {
    var usage = VendorUsage(readings[0])
    for reading in readings.dropFirst() { usage.update(with: reading) }
    return UsageCard(vendor: readings[0].vendor, usage: usage, now: now, calendar: utc, clock: clock)
}

private func reset(
    _ title: String? = "Example", status: String? = nil, expires: String?, clears: [String]? = nil, left: Int? = nil
) -> LimitResets.Reset {
    LimitResets.Reset(title: title, status: status, expiresAt: expires.map(date), clears: clears, resetsLeft: left)
}

extension UsageCard {
    fileprivate var names: [String] {
        lines.map { line in
            switch line {
            case .limit(let limit): limit.name
            case .fact(let fact): fact.name
            }
        }
    }
}

@Suite struct UsageBarTests {
    /// The bars of the approved page, 18 blocks wide.
    @Test(arguments: [(27.0, 5), (56, 10), (45, 8), (2, 0), (76, 13), (0, 0), (94, 17), (41, 7), (99.9, 17), (100, 18)])
    func blocksFillToTheNearest(percent: Double, filled: Int) {
        #expect(UsageBar.filledBlocks(percent: percent, count: 18) == filled)
    }

    @Test(arguments: [
        (0.43, 7), (0.34, 6), (0.29, 5), (0.5, 8), (0.01, 0), (0.45, 7), (0, 0), (1, 17), (1.5, 17), (-1, 0),
    ])
    func theMarkSitsUnderABlock(elapsed: Double, index: Int) {
        #expect(UsageBar.paceBlock(elapsed: elapsed, count: 18) == index)
    }

    @Test func aBarWithoutRoomHasNothingToDraw() {
        #expect(UsageBar.filledBlocks(percent: 50, count: 0) == 0)
        #expect(UsageBar.paceBlock(elapsed: 0.5, count: 0) == nil)
    }
}

@Suite struct UsageStandingTests {
    @Test func theShortWindowComesFirstInEachGroup() {
        let limits = [
            limit(.weekly, "Gemini"), limit(.session, "Gemini"), limit(.weekly, "Other"), limit(.session, "Other"),
        ]
        #expect(
            card(reading(.antigravity, limits: limits)).names == [
                "Gemini 5h", "Gemini weekly", "Other 5h", "Other weekly",
            ])
        let claude = [limit(.weekly), limit(.weekly, "Fable"), limit(.session)]
        #expect(card(reading(.claude, limits: claude)).names == ["Session", "Weekly", "Fable"])
    }

    @Test(arguments: [(89.9, 89, false), (90, 90, true), (100, 100, true), (120, 100, true), (-3, 0, false)])
    func ninetyPercentNeedsAttention(used: Double, whole: Int, needsAttention: Bool) {
        let limit = limit(.weekly, used: used)
        #expect(limit.wholePercent == whole)
        #expect(limit.needsAttention(at: now) == needsAttention)
    }

    @Test func aShareWorkedOutFromTheRestLosesNoPercent() {
        for remaining in 0...100 {
            #expect(limit(.weekly, used: (1 - Double(remaining) / 100) * 100).wholePercent == 100 - remaining)
        }
    }

    @Test func aLimitThatHasResetNeedsNoAttention() {
        #expect(!limit(.weekly, used: 95, left: 0).needsAttention(at: now))
        #expect(!limit(.weekly, used: nil).needsAttention(at: now))
        #expect(limit(.weekly, used: 95, left: nil).needsAttention(at: now))
    }

    @Test func elapsedShareStaysWithinTheWindow() {
        #expect(limit(.session, left: 9_000).elapsedShare(at: now) == 0.5)
        #expect(limit(.session, left: 20_000).elapsedShare(at: now) == 0)
        #expect(limit(.session, left: nil).elapsedShare(at: now) == nil)
    }

    @Test(arguments: [
        ("2026-12-25T08:52:00Z", true), ("2026-12-25T08:52:01Z", false), ("2026-12-22T08:52:00Z", false),
    ])
    func aResetNeedsAttentionInItsLastThreeDays(expires: String, needsAttention: Bool) {
        let resets = LimitResets(availableCount: 1, resets: [reset(expires: expires)])
        #expect(resets.needsAttention(at: now) == needsAttention)
        let used = LimitResets(availableCount: 0, resets: [reset(status: "redeemed", expires: expires)])
        #expect(!used.needsAttention(at: now))
    }

    @Test func resetsThatExpiredSinceTheyWereReadAreGone() {
        // Claude's total is added up from the list; Codex gives its own.
        let claude = LimitResets(
            availableCount: 4,
            resets: [
                reset(expires: "2026-12-22T08:00:00Z", left: 1), reset(expires: "2026-12-20T00:00:00Z", left: 1),
                reset(expires: nil, left: 2),
            ], readAt: date("2026-12-21T00:00:00Z"))
        #expect(claude.count(at: now, checkedAt: now) == 2)
        #expect(claude.usable(at: now).count == 1)
        let codex = LimitResets(
            availableCount: 1,
            resets: [
                reset(expires: "2026-12-20T00:00:00Z"), reset(status: "Available", expires: "2026-12-22T08:00:00Z"),
            ])
        #expect(codex.count(at: now, checkedAt: date("2026-12-21T00:00:00Z")) == 0)
        #expect(codex.count(at: now, checkedAt: now) == 1)
        #expect(LimitResets(availableCount: nil, resets: nil).count(at: now, checkedAt: now) == nil)
    }

    @Test func standingNeedsOneVendorThatAnswered() {
        let well = VendorUsage(reading(.claude, limits: [limit(.weekly)]))
        let full = VendorUsage(reading(.chatGPT, limits: [limit(.weekly, used: 90)]))
        let gone = VendorUsage(reading(.antigravity, .notInstalled))
        var silent = full
        silent.update(with: reading(.chatGPT, .notAnswering))
        #expect(UsageStanding([], at: now) == .unread)
        #expect(UsageStanding([gone, silent], at: now) == .unread)
        #expect(UsageStanding([gone, well], at: now) == .well)
        #expect(UsageStanding([well, full], at: now) == .attention)
        // Its last reading still holds: the window hasn't started again.
        #expect(UsageStanding([well, silent], at: now) == .attention)
    }
}

@Suite struct UsageCardTests {
    @Test func aLimitShowsItsUseAndTheTimeLeft() {
        let card = card(reading(.claude, plan: "Max", limits: [limit(.session, used: 27, left: 9_000)]))
        #expect(card.label == "Max")
        #expect(card.note == nil)
        #expect(
            card.lines == [
                .limit(
                    .init(
                        name: "Session", usedPercent: 27, used: "27%", elapsed: 0.5, left: "2h 30m",
                        needsAttention: false))
            ])
    }

    @Test func anUnknownPlanLeavesNoLabel() {
        let card = card(reading(.antigravity, limits: [limit(.session, "Gemini", left: nil)]))
        #expect(card.label == nil)
        #expect(card.resets == nil)
        guard case .limit(let limit) = card.lines.first else {
            Issue.record("No limit")
            return
        }
        #expect(limit.left == nil && limit.elapsed == nil)
    }

    @Test func whatIsNotKnownIsNeverZero() {
        let card = card(reading(.chatGPT, limits: [limit(.session, used: 40, left: -60), limit(.weekly, used: nil)]))
        #expect(
            card.lines == [
                .fact(.init(name: "Session", detail: "has reset since", value: "unknown")),
                .fact(.init(name: "Weekly", value: "unknown")),
            ])
        #expect(card.resets?.value == "unknown")
        #expect(card.resets?.canOpen == false)
        #expect(card.tokens.isEmpty)
    }

    @Test func onlyTheResetsAboutToExpireStandOutInTheList() {
        let resets = LimitResets(
            availableCount: 3,
            resets: [
                reset(expires: "2027-03-09T23:59:00Z"), reset(expires: "2026-12-23T23:59:00Z"), reset(expires: nil),
            ])
        let shown = card(reading(.chatGPT, resets: resets)).resets
        #expect(shown?.needsAttention == true)
        #expect(shown?.items.map(\.needsAttention) == [true, false, false])
    }

    @Test func noResetsAreStillShown() {
        let card = card(reading(.chatGPT, resets: LimitResets(availableCount: 0, resets: [])))
        #expect(card.resets?.value == "0 left")
        #expect(card.resets?.detail == nil)
        #expect(card.resets?.canOpen == false)
    }

    @Test func resetsOpenToAListWithTheDateTheyWereRead() {
        let resets = LimitResets(
            availableCount: 3,
            resets: [
                reset("Example part", expires: "2027-03-09T23:59:00Z", clears: ["weekly_example"], left: 1),
                reset(expires: "2026-12-25T23:59:00Z", clears: ["session", "weekly_all", "example_model"], left: 2),
            ], readAt: date("2026-12-21T22:18:00Z"))
        let shown = card(reading(.claude, resets: resets)).resets
        #expect(shown?.value == "3 left")
        #expect(shown?.detail == "first expires 25 Dec")
        #expect(
            shown?.items == [
                .init(
                    title: "Example, 2 left", expires: "expires 25 Dec, 23:59",
                    refills: "refills Session, Weekly and Example model", needsAttention: false),
                .init(
                    title: "Example part", expires: "expires 9 Mar, 23:59", refills: "refills Example",
                    needsAttention: false),
            ])
        #expect(shown?.source == "Read 21 Dec, 22:18, from Claude Desktop")
        let twelveHour = card(reading(.claude, resets: resets), clock: .twelveHour).resets
        #expect(twelveHour?.source == "Read 21 Dec, 10:18PM, from Claude Desktop")
        let single = LimitResets(availableCount: 1, resets: [reset(nil, expires: "2027-12-25T00:00:00Z")])
        #expect(card(reading(.chatGPT, resets: single)).resets?.detail == "expires 25 Dec 2027")
    }

    @Test(arguments: [
        (UsageState.notInstalled, "not installed", "Codex isn\u{2019}t on this Mac."),
        (.signedOut, "signed out", "Codex is signed out."),
        (.notAnswering, "not answering", "Codex isn\u{2019}t answering."),
        (.outOfDate, "out of date", "Codex\u{2019}s answer can\u{2019}t be read."),
    ])
    func eachFailureSaysWhatItIs(state: UsageState, label: String, what: String) {
        let card = card(reading(.chatGPT, state))
        #expect(card.label == label)
        #expect(card.note?.what == what)
        #expect(card.note?.todo != nil)
        #expect(card.lines.isEmpty)
        #expect(card.resets == nil)
    }

    @Test func aSignedOutClaudeStillHasItsResets() {
        let none = card(reading(.claude, .signedOut)).resets
        #expect(none?.value == "unknown")
        #expect(none?.detail == "no reading found")
        #expect(none?.hint != nil)
        let kept = LimitResets(availableCount: 1, resets: nil)
        #expect(card(reading(.claude, .signedOut, resets: kept)).resets?.value == "1 left")
    }

    @Test func theLastReadingStaysWhileTheToolIsSilent() {
        let last = reading(
            .chatGPT, readAt: date("2026-12-21T21:40:00Z"), plan: "Plus", limits: [limit(.weekly, used: 41)],
            resets: LimitResets(availableCount: 0, resets: []), tokens: TokenHistory(days: [:]))
        let silent = card(last, reading(.chatGPT, .notAnswering))
        #expect(silent.label == "Plus")
        #expect(silent.note?.what == "Last read 21 Dec, 21:40. Codex isn\u{2019}t answering.")
        #expect(silent.names == ["Weekly"])
        #expect(silent.resets?.value == "0 left")
        #expect(silent.tokens.isEmpty)
        // Another account may sign in next.
        #expect(card(last, reading(.chatGPT, .signedOut)).lines.isEmpty)
        #expect(card(last, reading(.chatGPT, .signedOut), reading(.chatGPT, .notAnswering)).lines.isEmpty)
    }

    @Test func aFirstCheckAndAPlanWithoutLimitsSaySo() {
        let first = UsageCard(vendor: .claude, usage: nil, now: now, calendar: utc, clock: .twentyFourHour)
        #expect(first.label == "checking")
        #expect(first.note?.what == "Asking Claude Code\u{2026}")
        #expect(card(reading(.claude)).note?.what == "Claude Code gave no limits.")
    }

    @Test func tokensAddUpByDay() {
        let days = ["2026-12-21": 8_400_000, "2026-12-10": 204_200_000, "2026-11-22": 5]
        #expect(
            card(reading(.chatGPT, tokens: TokenHistory(days: days))).tokens == [
                .init(name: "Today", value: "0 tokens"), .init(name: "Yesterday", value: "8.4M tokens"),
                .init(name: "Last 30 days", value: "212.6M tokens"),
            ])
    }

    @Test(arguments: [
        (1, "1 token"), (999, "999 tokens"), (1_000, "1.0K tokens"), (999_949, "999.9K tokens"),
        (999_950, "1.0M tokens"), (999_950_000, "1.0B tokens"),
    ])
    func tokenAmountsNeverReachAThousand(count: Int, label: String) {
        #expect(UsageText.tokens(count) == label)
    }

    @Test(arguments: [
        (0.0, "1m"), (61, "2m"), (3_600, "1h"), (10_260, "2h 51m"), (86_400, "1d"), (399_600, "4d 15h"),
    ])
    func timeLeftKeepsTwoUnits(seconds: TimeInterval, label: String) {
        #expect(UsageText.timeLeft(until: now + seconds, now: now) == label)
    }
}
