import Foundation
import Testing

@testable import PeepingTomCore

/// 07:55 on Dec 22, 2026, UTC.
private let now = Date(timeIntervalSince1970: 1_797_926_100)
private let day: TimeInterval = 86_400

private func limit(
    _ used: Double?, scope: String? = nil, window: UsageLimit.Window = .weekly, resetsAt: Date? = now + 2 * day
) -> UsageLimit {
    UsageLimit(window: window, scope: scope, usedPercent: used, windowDuration: 7 * day, resetsAt: resetsAt)
}

private func reset(
    _ expiresAt: Date?, title: String? = "Full reset", status: String? = "available", left: Int? = nil
) -> LimitResets.Reset {
    LimitResets.Reset(title: title, status: status, expiresAt: expiresAt, resetsLeft: left)
}

private func usage(
    _ limits: [UsageLimit] = [], resets: [LimitResets.Reset] = [], state: UsageState = .ready
) -> VendorUsage {
    VendorUsage(
        UsageReading(
            vendor: .claude, state: state, readAt: now, limits: limits,
            resets: LimitResets(availableCount: resets.count, resets: resets)))
}

extension UsageAlerts {
    /// Gives every alert that is due.
    mutating func judge(_ usage: VendorUsage, at now: Date) -> [UsageAlert] {
        let alerts = due(for: usage, at: now)
        for alert in alerts { record(alert, at: now) }
        return alerts
    }
}

/// The number of alerts each check in turn gives.
private func counts(_ checks: [(VendorUsage, Date)]) -> [Int] {
    var alerts = UsageAlerts()
    return checks.map { alerts.judge($0.0, at: $0.1).count }
}

@Suite struct UsageAlertsTests {
    @Test func aLimitAlertsFromNinetyPercent() {
        #expect(counts([(usage([limit(89.9)]), now)]) == [0])
        #expect(counts([(usage([limit(90)]), now)]) == [1])
        #expect(counts([(usage([limit(nil)]), now)]) == [0])
    }

    @Test func aWindowAlertsOnceDespiteJitter() {
        let end = now + 2 * day
        let checks = [end, end + 290, end - 290, end + 240, end + 300].map {
            (usage([limit(95, resetsAt: $0)]), now)
        }
        #expect(counts(checks) == [1, 0, 0, 0, 0])
    }

    @Test func aDipBelowTheThresholdDoesNotAlertAgain() {
        #expect(counts([95, 80, 95].map { (usage([limit($0)]), now) }) == [1, 0, 0])
    }

    @Test func aNewWindowAlertsAgain() {
        let end = now + 2 * day
        let next = usage([limit(95, resetsAt: end + 7 * day)])
        #expect(counts([(usage([limit(95)]), now), (next, now), (next, end + day)]) == [1, 1, 0])
    }

    @Test func aMuchEarlierEndIsAnotherWindow() {
        let full = usage([limit(95)])
        let earlier = usage([limit(95, resetsAt: now + day)])
        #expect(counts([(full, now), (earlier, now), (earlier, now), (full, now)]) == [1, 1, 0, 0])
    }

    @Test func eachLimitAlertsOnItsOwn() {
        let limits = [limit(95), limit(95, window: .session), limit(95, scope: "Fable")]
        #expect(counts([(usage(limits), now), (usage(limits), now)]) == [3, 0])
    }

    @Test func aLimitThatHasResetDoesNotAlert() {
        #expect(counts([(usage([limit(95, resetsAt: now)]), now)]) == [0])
    }

    @Test func aLimitWithoutAnEndAlertsAgainOnlyAfterItsUseFell() {
        let full = usage([limit(95, resetsAt: nil)])
        let empty = usage([limit(0, resetsAt: nil)])
        #expect(counts([(full, now), (full, now + day), (empty, now), (full, now)]) == [1, 0, 0, 1])
        // The end turning up or going missing is not a new window.
        #expect(counts([(full, now), (usage([limit(95)]), now), (full, now)]) == [1, 0, 0])
    }

    @Test func aResetAlertsWithinThreeDaysOfExpiring() {
        #expect(counts([(usage(resets: [reset(now + 3 * day + 1)]), now)]) == [0])
        #expect(counts([(usage(resets: [reset(now + 3 * day)]), now)]) == [1])
        #expect(counts([(usage(resets: [reset(nil)]), now)]) == [0])
    }

    @Test func anExpiredOrUsedResetDoesNotAlert() {
        let resets = [reset(now), reset(now + day, status: "redeemed"), reset(now + day, left: 0)]
        #expect(counts([(usage(resets: resets), now)]) == [0])
    }

    @Test func aResetAlertsOnceAndAnotherOneAgain() {
        let first = reset(now + day)
        let jittered = reset(now + day + 200)
        let second = reset(now + 2 * day)
        let other = reset(now + day, title: nil)
        let checks = [[first], [jittered], [first, second], [first, second, other]].map {
            (usage(resets: $0), now)
        }
        #expect(counts(checks) == [1, 0, 1, 1])
    }

    @Test func aSignedOutToolStillAlertsForItsResets() {
        #expect(counts([(usage(resets: [reset(now + day)], state: .signedOut), now)]) == [1])
    }

    @Test func anAlertIsDueUntilItIsRecordedOrWhileItIsBeingSent() throws {
        var alerts = UsageAlerts()
        let full = usage([limit(95)], resets: [reset(now + day)])
        let due = alerts.due(for: full, at: now)
        #expect(due.count == 2)
        #expect(alerts.due(for: full, at: now) == due)
        #expect(alerts.due(for: full, at: now, pending: due).isEmpty)
        #expect(alerts.due(for: full, at: now, pending: [due[1]]) == [due[0]])
        let isNew = [alerts.record(due[0], at: now), alerts.record(due[0], at: now)]
        #expect(isNew == [true, false])
        #expect(alerts.due(for: full, at: now) == [due[1]])
    }

    @Test func oldRecordsAreForgotten() {
        var alerts = UsageAlerts()
        _ = alerts.judge(usage([limit(95)], resets: [reset(now + day)]), at: now)
        #expect(alerts != UsageAlerts())
        _ = alerts.judge(usage(), at: now + 2 * day + UsageAlerts.jitter + 1)
        #expect(alerts == UsageAlerts())
    }

    @Test func theRecordsSurviveSaving() throws {
        var alerts = UsageAlerts()
        _ = alerts.judge(usage([limit(95)]), at: now)
        var saved = try JSONDecoder().decode(UsageAlerts.self, from: JSONEncoder().encode(alerts))
        #expect(saved.judge(usage([limit(95)]), at: now).isEmpty)
    }
}
