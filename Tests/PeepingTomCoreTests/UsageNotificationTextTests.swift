import Foundation
import Testing

@testable import PeepingTomCore

private let utc = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// 07:55 on Dec 22, 2026, UTC.
private let now = Date(timeIntervalSince1970: 1_797_926_100)
/// 23:59 on Dec 25.
private let expiry = now + 3 * 86_400 + 16 * 3_600 + 4 * 60
/// 22:18 on Dec 21.
private let read = now - 9 * 3_600 - 37 * 60

private func text(
    _ vendor: UsageVendor, _ subject: UsageAlert.Subject, style: ClockStyle = .twentyFourHour
) -> UsageNotificationText {
    UsageNotificationText(UsageAlert(vendor: vendor, subject: subject), now: now, calendar: utc, style: style)
}

private func limit(
    _ used: Double, scope: String? = nil, window: UsageLimit.Window = .weekly, after: TimeInterval? = nil
) -> UsageAlert.Subject {
    .limit(
        UsageLimit(
            window: window, scope: scope, usedPercent: used, windowDuration: nil, resetsAt: after.map { now + $0 }))
}

private func reset(title: String? = "Full reset", readAt: Date? = nil) -> UsageAlert.Subject {
    .reset(LimitResets.Reset(title: title, status: nil, expiresAt: expiry), readAt: readAt)
}

@Suite struct UsageNotificationTextTests {
    @Test func aLimitsTitleNamesTheVendorAndLimit() {
        #expect(text(.chatGPT, limit(94)).title == "ChatGPT weekly: 94% used")
        #expect(text(.claude, limit(90, window: .session)).title == "Claude session: 90% used")
        #expect(text(.claude, limit(90, scope: "Fable")).title == "Claude Fable: 90% used")
        #expect(text(.antigravity, limit(92.7, scope: "Gemini")).title == "Antigravity Gemini weekly: 92% used")
    }

    @Test func aLimitsBodySaysWhenItResets() {
        let days: TimeInterval = 3 * 86_400 + 20 * 3_600
        #expect(text(.chatGPT, limit(94, after: days)).body == "It resets in 3 days 20 hours.")
        #expect(text(.chatGPT, limit(94, after: 86_400)).body == "It resets in 1 day.")
        #expect(text(.chatGPT, limit(94, after: 3_660)).body == "It resets in 1 hour 1 minute.")
        #expect(text(.chatGPT, limit(94, after: 30)).body == "It resets in 1 minute.")
        #expect(text(.chatGPT, limit(94)).body == "")
    }

    @Test(arguments: [1e30, .infinity, .greatestFiniteMagnitude])
    func anAbsurdlyLateTimeIsStillWorded(seconds: TimeInterval) {
        #expect(text(.chatGPT, limit(94, after: seconds)).body == "It resets in 36500 days.")
        #expect(UsageText.timeLeft(until: now + seconds, now: now) == "36500d")
        #expect(UsageText.timeLeft(until: now - seconds, now: now) == "1m")
    }

    @Test func anAbsurdlyLateExpiryIsStillWorded() {
        let reset = LimitResets.Reset(title: "Full reset", status: nil, expiresAt: Date(timeIntervalSince1970: 1e30))
        #expect(text(.claude, .reset(reset, readAt: nil)).body.hasPrefix("Full reset, "))
    }

    @Test func aResetSaysWhenItExpires() {
        let text = text(.claude, reset())
        #expect(text.title == "Claude reset expires soon")
        #expect(text.body == "Full reset, 25 Dec at 23:59.")
    }

    @Test func anEarlierReadingIsDatedAndTimesFollowTheClock() {
        #expect(
            text(.claude, reset(readAt: read)).body == "Full reset, 25 Dec at 23:59. Last read 21 Dec, 22:18.")
        #expect(
            text(.claude, reset(readAt: read), style: .twelveHour).body
                == "Full reset, 25 Dec at 11:59PM. Last read 21 Dec, 10:18PM.")
    }

    @Test func aResetWithoutATitleHasAPlainName() {
        #expect(text(.chatGPT, reset(title: nil)).body == "Limit reset, 25 Dec at 23:59.")
    }

    @Test func differentAlertsHaveDifferentIdentifiers() {
        let ids = [
            text(.claude, limit(90)), text(.claude, limit(90, window: .session)),
            text(.chatGPT, limit(90)), text(.claude, reset()),
        ].map(\.id)
        #expect(Set(ids).count == ids.count)
    }
}
