import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct DiskLimitsTests {
    private let defaults = UserDefaults(suiteName: "com.example.disk-limits.\(UUID())")!
    private let gigabyte: UInt64 = 1_000_000_000

    /// Twenty minutes in which the disk took 40 GB and one program wrote 4.
    private func history() -> (DiskHistory, Date) {
        var history = DiskHistory()
        let start = Date(timeIntervalSince1970: 1_797_926_100)
        for step in 0...4 {
            history.add(
                DiskReading(
                    bootSession: "boot", counter: DiskCounter(source: .smart, bytes: UInt64(step) * 10 * gigabyte),
                    processes: [ProcessWrites(key: "7:1", name: "indexer", bytes: UInt64(step) * gigabyte)]),
                at: start + Double(step) * 300)
        }
        return (history, start + 1_200)
    }

    private func limits(program: Int = 5, hour: Int = 50, day: Int = 200) -> DiskLimits {
        var limits = DiskLimits()
        (limits[.programHour], limits[.diskHour], limits[.diskDay]) = (program, hour, day)
        return limits
    }

    @Test func theyAreSavedAndStandardUntilThen() {
        #expect(DiskLimits(defaults: defaults) == .standard)
        limits(program: 7, hour: 80, day: 900).save(to: defaults)
        #expect(DiskLimits(defaults: defaults) == limits(program: 7, hour: 80, day: 900))
    }

    @Test(arguments: ["nonsense", #"{"programHour":0,"diskHour":50,"diskDay":200}"#])
    func damagedOnesReadAsStandard(saved: String) {
        defaults.set(Data(saved.utf8), forKey: "diskLimits")
        #expect(DiskLimits(defaults: defaults) == .standard)
    }

    @Test func settingStaysInRange() {
        #expect(limits(program: -3)[.programHour] == 1)
        #expect(limits(day: 1_000_000)[.diskDay] == 10_000)
    }

    @Test(
        arguments: [
            ("50", 50), (" 50 GB ", 50), ("8gb", 8), ("10000", 10_000), ("0", nil), ("10001", nil), ("", nil),
            ("-5", nil), ("2.5", nil), ("99999999999999999999999", nil), ("fifty", nil),
        ] as [(String, Int?)])
    func readsWhatIsTyped(text: String, gigabytes: Int?) {
        #expect(DiskLimits.gigabytes(text) == gigabytes)
    }

    @Test func theyDecideWhatNeedsAttention() {
        let (history, now) = history()
        #expect(DiskSummary(history: history, now: now).exceeded.isEmpty)
        #expect(DiskSummary(history: history, now: now, limits: limits(program: 4)).exceeded == [.programHour])
        #expect(DiskSummary(history: history, now: now, limits: limits(hour: 40)).exceeded == [.diskHour])
        #expect(DiskSummary(history: history, now: now, limits: limits(day: 40)).exceeded == [.diskDay])
    }

    @Test func aRaisedLimitIsToldAgainWhenReached() {
        var (history, now) = history()
        func alerts(_ limits: DiskLimits) -> [DiskAlert.Subject] {
            history.judge(at: now, limits: limits, causes: [:]).alerts.map(\.subject)
        }
        #expect(alerts(limits(hour: 20)) == [.diskHour])
        // Lower still: the same news, so nothing more.
        #expect(alerts(limits(hour: 10)).isEmpty)
        #expect(alerts(limits(hour: 60)).isEmpty)
        #expect(alerts(limits(hour: 30)) == [.diskHour])
        #expect(alerts(limits(program: 2, hour: 30)) == [.program("indexer")])
        #expect(alerts(limits(program: 3, hour: 30)) == [.program("indexer")])
        #expect(alerts(limits(program: 3, hour: 30)).isEmpty)
    }

    @Test func theNotificationNamesTheLimit() {
        let alert = DiskAlert(subject: .diskHour, bytes: 90 * gigabyte)
        let text = DiskNotificationText(
            alert, limits: limits(hour: 80), calendar: Calendar(identifier: .gregorian), style: .twentyFourHour)
        #expect(text.body == "90.0 GB in the last hour, over the 80 GB alert.")
    }
}
