import Foundation
import Testing

@testable import PeepingTomCore

private let gigabyte: UInt64 = 1_000_000_000

private let utc = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// 08:52 on Dec 22, 2026, UTC.
private let now = Date(timeIntervalSince1970: 1_797_929_520)

/// A day whose hours took the given gigabytes, oldest first, read at the start and end of each hour.
private func summary(_ hours: [UInt64]) -> DiskSummary {
    var history = DiskHistory()
    var total: UInt64 = 0
    for index in 0...hours.count {
        if index > 0 { total += hours[index - 1] * gigabyte }
        history.add(
            DiskReading(
                bootSession: "boot", counter: DiskCounter(source: .smart, bytes: total),
                processes: [ProcessWrites(key: "1", name: "indexer", bytes: 0)]),
            at: now - Double(hours.count - index) * 3_600)
    }
    return DiskSummary(history: history, now: now)
}

@Suite struct DiskTextTests {
    @Test(arguments: [
        (0, "0 GB"), (999_999, "under 1 MB"), (85_000_000, "85 MB"), (94_999_999, "95 MB"), (95_000_000, "0.1 GB"),
        (900_000_000, "0.9 GB"), (111_400_000_000, "111.4 GB"), (999_949_999_999, "999.9 GB"),
        (999_950_000_000, "1.0 TB"), (1_400_000_000_000, "1.4 TB"),
    ])
    func sizes(bytes: UInt64, label: String) {
        #expect(DiskText.size(bytes) == label)
    }

    @Test func percentages() {
        #expect(DiskText.percent(0.222) == "22%")
        #expect(DiskText.percent(0.004) == "<1%")
        #expect(DiskText.percent(0) == "0%")
        #expect(DiskText.percent(1) == "100%")
    }

    @Test func meterLinesNameTheirLimit() {
        #expect(DiskText.meterDetail(.diskHour, of: .standard, isOver: true) == "over 50 GB alert")
        #expect(DiskText.meterDetail(.diskDay, of: .standard, isOver: false) == "alert at 200 GB")
    }

    @Test func aProgramsSpikeSaysSinceWhenOnEitherClock() {
        let spike = DiskSpike(program: "indexer", bytes: 61_300_000_000, since: now - 57 * 60)
        let day = summary([1])
        #expect(DiskText.title(spike) == "indexer")
        #expect(
            DiskText.detail(spike, in: day, calendar: utc, style: .twentyFourHour) == "wrote 61.3 GB since about 07:55")
        #expect(
            DiskText.detail(spike, in: day, calendar: utc, style: .twelveHour) == "wrote 61.3 GB since about 7:55AM")
    }

    @Test func aSpikeThatBeganYesterdayStillReadsAsATime() {
        let midnight = utc.startOfDay(for: now)
        let spike = DiskSpike(program: "indexer", bytes: 6 * gigabyte, since: midnight - 300)
        #expect(
            DiskText.detail(spike, in: summary([1]), calendar: utc, style: .twentyFourHour)
                == "wrote 6.0 GB since about 23:55")
    }

    @Test func aWholeDiskSpikeNamesTheWindowOverItsLimit() throws {
        let hour = summary([60])
        let day = summary([41, 41, 41, 41, 41, 1])
        let title = DiskText.title(try #require(hour.spike))
        #expect(title == "Heavy writes")
        #expect(
            DiskText.detail(try #require(hour.spike), in: hour, calendar: utc, style: .twentyFourHour)
                == "60.0 GB in the last hour")
        #expect(
            DiskText.detail(try #require(day.spike), in: day, calendar: utc, style: .twentyFourHour)
                == "206.0 GB in the last 24 hours")
    }

    @Test func aCauseSaysWhereItWasFoundOrHowMuchItExplains() {
        var spike = DiskSpike(program: "indexer", bytes: 6 * gigabyte)
        #expect(DiskText.cause(spike).note == "unknown")
        spike.cause = DiskCause(reason: "It updated", size: 7 * gigabyte, source: .log)
        #expect(DiskText.cause(spike) == ("from its own log", "It updated"))
        spike.cause?.source = .records
        #expect(DiskText.cause(spike).note == "from its own records")
        spike.cause?.size = 4_700_000_000
        #expect(DiskText.cause(spike).note == "explains up to 4.7 GB")
        #expect(DiskText.cause(DiskSpike(bytes: 60 * gigabyte)).reason == "No single program stands out")
    }

    @Test func writesInAGapAreUnnamed() {
        let day = summary([3])
        #expect(day.unnamedBytes == 3 * gigabyte)
        #expect(day.gapBytes == 3 * gigabyte)
        #expect(DiskText.unnamedDetail(day) == "system, short-lived or between checks")
    }

    @Test func amountsTakeTwoReadings() {
        #expect(!DiskSummary(history: DiskHistory(), now: now).hasReadings)
        #expect(!summary([]).hasReadings)
        #expect(summary([0]).hasReadings)
    }
}

@Suite struct DiskChartTests {
    private func chart(_ hours: [UInt64], calendar: Calendar = utc, at style: ClockStyle = .twentyFourHour) -> DiskChart
    {
        DiskChart(summary(hours), calendar: calendar, style: style)
    }

    @Test func aQuietDayFillsTheChartAndHasNoLimitLine() {
        let chart = chart(Array(repeating: 1, count: 23) + [4])
        #expect(chart.bars.count == 24)
        #expect(chart.bars.last == .init(height: 1, isOver: false))
        #expect(chart.bars.first?.height == 0.25)
        #expect(chart.limitHeight == nil)
        #expect(chart.labelSide == nil)
    }

    @Test func aDayWithoutWritesIsFlat() {
        let chart = chart(Array(repeating: 0, count: 24))
        #expect(chart.bars.allSatisfy { $0.height == 0 && !$0.isOver })
    }

    @Test func theLimitsLabelKeepsClearOfTallBars() {
        let low: [UInt64] = Array(repeating: 1, count: 23)
        #expect(chart(low + [100]).limitHeight == 0.5)
        #expect(chart(low + [100]).labelSide == .leading)
        #expect(chart([60] + low).labelSide == .trailing)
        #expect(chart([60] + low.dropLast(3) + [60, 1, 1]).labelSide == nil)
        // A last bar that stays under the line would still be behind the label.
        #expect(chart([60] + low.dropLast() + [40]).labelSide == nil)
    }

    @Test func theLimitLineSkipsTheHoursThatReachedIt() {
        let low: [UInt64] = Array(repeating: 1, count: 20)
        #expect(chart([60, 1, 60, 60] + low).limitSpans == [1..<2, 4..<24])
        #expect(chart(low + [1, 1, 1, 60]).limitSpans == [0..<23])
        #expect(chart(Array(repeating: 60, count: 24)).limitSpans.isEmpty)
        #expect(chart(low + [1, 1, 1, 1]).limitSpans.isEmpty)
    }

    @Test func ticksFallOnWholeHours() {
        let ticks = chart(Array(repeating: 1, count: 24)).ticks
        #expect(ticks.map(\.label) == ["09:00", "15:00", "21:00", "03:00"])
        #expect(abs((ticks.first?.position ?? 0) - 8.0 / 1_440) < 1e-9)
        #expect(chart([1], at: .twelveHour).ticks.map(\.label) == ["9:00AM", "3:00PM", "9:00PM", "3:00AM"])
        var india = utc
        india.timeZone = TimeZone(secondsFromGMT: 19_800)!
        #expect(chart([1], calendar: india).ticks.first?.label == "15:00")
    }

    @Test(
        arguments: [
            (0, 0), (1, 1), (3_200_000_000, 2), (49_999_999_999, 23), (50_000_000_000, 24), (90_000_000_000, 24),
        ] as [(UInt64, Int)])
    func onlyAReachedLimitFillsTheHourMeter(bytes: UInt64, filled: Int) {
        #expect(DiskChart.filledBlocks(bytes, limit: 50_000_000_000, count: 24) == filled)
    }

    @Test func theDayMeterMatchesTheApprovedFrames() {
        for count in [0, -1] {
            #expect(DiskChart.filledBlocks(60_000_000_000, limit: 50_000_000_000, count: count) == 0)
        }
        #expect(DiskChart.filledBlocks(50_400_000_000, limit: 200_000_000_000, count: 24) == 6)
        #expect(DiskChart.filledBlocks(111_400_000_000, limit: 200_000_000_000, count: 24) == 14)
    }
}
