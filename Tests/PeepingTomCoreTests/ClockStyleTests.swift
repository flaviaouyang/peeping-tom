import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct ClockStyleTests {
    private let toronto: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        toronto.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test func midnightAndNoonOnBothClocks() {
        #expect(ClockStyle.twentyFourHour.time(hour: 0, minute: 0) == "00:00")
        #expect(ClockStyle.twelveHour.time(hour: 0, minute: 0) == "12:00AM")
        #expect(ClockStyle.twelveHour.time(hour: 12, minute: 5) == "12:05PM")
        #expect(ClockStyle.twelveHour.time(hour: 23, minute: 59) == "11:59PM")
        #expect(ClockStyle.twentyFourHour.hour(9) == "09")
        #expect(ClockStyle.twelveHour.hour(0) == "12AM")
        #expect(ClockStyle.twelveHour.hour(12) == "12PM")
        #expect(ClockStyle.twelveHour.hour(14) == "2PM")
    }

    @Test func summariesReadOnTheTwelveHourClock() {
        let clock = ClockStyle.twelveHour
        #expect(CalendarSchedule(minutes: [0], hours: [9, 21]).summary(clock) == "Every day at 9:00AM and 9:00PM")
        #expect(
            CalendarSchedule(minutes: [30], hours: Array(9...17)).summary(clock)
                == "Every day, hourly from 9:30AM to 5:30PM")
        #expect(CalendarSchedule(hours: [0, 14]).summary(clock) == "Every day, every minute of the 12AM and 2PM hours")
        #expect(CalendarSchedule(hours: [12]).summary(clock) == "Every day, every minute of the 12PM hour")
        #expect(CalendarSchedule(hours: [9]).summary() == "Every day, every minute of hour 09")
        #expect(CalendarSchedule(minutes: [0], hours: [9, 21]).timing(clock) == "At 9:00AM and 9:00PM")
    }

    @Test func timeLabelsReadOnTheTwelveHourClock() {
        let now = date(14, 8, 52)
        #expect(TimeText.clock(date(14, 17, 5), now: now, calendar: toronto, style: .twelveHour) == "5:05PM")
        #expect(TimeText.clock(date(16, 0, 30), now: now, calendar: toronto, style: .twelveHour) == "Wed 12:30AM")
        #expect(TimeText.row(date(14, 23, 59), now: now, calendar: toronto, style: .twelveHour).when == "11:59PM")
        #expect(TimeText.row(date(14, 23, 59), now: now, calendar: toronto).when == "23:59")
        let march = toronto.date(from: DateComponents(year: 2027, month: 3, day: 1, hour: 6, minute: 30))!
        #expect(
            TimeText.clock(march, now: now, calendar: toronto, style: .twelveHour, withTime: true) == "Mar 1, 6:30AM")
        let leapDay = toronto.date(from: DateComponents(year: 2028, month: 2, day: 29))!
        #expect(
            TimeText.clock(leapDay, now: now, calendar: toronto, style: .twelveHour, withTime: true)
                == "Feb 29 2028, 12:00AM")
    }

    @Test func theHourCycleDecidesTheClock() {
        #expect(ClockStyle(hourCycle: .oneToTwelve) == .twelveHour)
        #expect(ClockStyle(hourCycle: .zeroToEleven) == .twelveHour)
        #expect(ClockStyle(hourCycle: .zeroToTwentyThree) == .twentyFourHour)
        #expect(ClockStyle(hourCycle: .oneToTwentyFour) == .twentyFourHour)
        for (identifier, expected) in [
            ("zh_Hant_TW", ClockStyle.twelveHour), ("ko_KR", .twelveHour), ("en_US@hours=h23", .twentyFourHour),
            ("de_DE@hours=h12", .twelveHour), ("de_DE", .twentyFourHour),
        ] {
            #expect(ClockStyle(hourCycle: Locale(identifier: identifier).hourCycle) == expected, "\(identifier)")
        }
    }

    @Test func aJobReadsOnTheTwelveHourClock() {
        var job = Job(label: "com.example.report", source: .userAgent)
        job.triggers = [.calendar(CalendarSchedule(minutes: [0], hours: [9, 17])), .atLoad]
        #expect(job.startSummary(.twelveHour) == "Every day at 9:00AM and 5:00PM and when loaded")
        let overview = JobOverview(job: job, now: date(14, 8, 52), calendar: toronto, clock: .twelveHour)
        #expect(overview.schedule.value == "9:00AM")
    }
}
