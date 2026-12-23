import Foundation
import Testing

@testable import PeepingTomCore

private let utc = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// 07:55 on Dec 22, 2026, UTC.
private let morning = Date(timeIntervalSince1970: 1_797_926_100)
/// 19:55 the same day.
private let evening = morning + 12 * 3_600

private func text(_ alert: DiskAlert, style: ClockStyle = .twentyFourHour) -> DiskNotificationText {
    DiskNotificationText(alert, calendar: utc, style: style)
}

private func program(since: Date? = morning, cause size: UInt64? = nil) -> DiskAlert {
    DiskAlert(
        subject: .program("com.example.indexer"), bytes: 61_300_000_000,
        cause: size.map { DiskCause(reason: "It rebuilt its index", size: $0) }, since: since)
}

@Suite struct DiskNotificationTextTests {
    @Test func aProgramsAlertSaysHowMuchSinceWhen() {
        let text = text(program())
        #expect(text.title == "com.example.indexer is writing a lot")
        #expect(text.body == "61.3 GB since about 07:55.")
    }

    @Test func timesFollowTheClock() {
        #expect(text(program(since: evening)).body == "61.3 GB since about 19:55.")
        #expect(text(program(since: evening), style: .twelveHour).body == "61.3 GB since about 7:55PM.")
    }

    @Test func withoutAStartItSaysTheLastHour() {
        #expect(text(program(since: nil)).body == "61.3 GB in the last hour.")
    }

    @Test func aKnownCauseFollows() {
        #expect(
            text(program(cause: 70_000_000_000)).body == "61.3 GB since about 07:55. It rebuilt its index.")
    }

    @Test func aPartialCauseSaysHowMuchItExplains() {
        #expect(
            text(program(cause: 9_000_000_000)).body
                == "61.3 GB since about 07:55. Likely cause of up to 9.0 GB: It rebuilt its index.")
    }

    @Test func theWholeDiskHasItsOwnWords() {
        let hour = text(DiskAlert(subject: .diskHour, bytes: 52_000_000_000))
        #expect(hour.title == "Heavy disk writes this hour")
        #expect(hour.body == "52.0 GB in the last hour, over the 50 GB alert.")
        let day = text(DiskAlert(subject: .diskDay, bytes: 210_000_000_000))
        #expect(day.title == "Heavy disk writes today")
        #expect(day.body == "210.0 GB in the last 24 hours, over the 200 GB alert.")
    }

    @Test func eachSubjectKeepsItsOwnIdentifier() {
        let alerts = [
            program(), program(cause: 70_000_000_000), DiskAlert(subject: .diskHour, bytes: 1),
            DiskAlert(subject: .diskDay, bytes: 1),
        ]
        #expect(Set(alerts.map { text($0).id }).count == alerts.count)
    }
}
