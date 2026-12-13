import Foundation
import Testing
@testable import PeepingTomCore

let toronto: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Toronto")!
    return calendar
}()

func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
    toronto.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
}

@Suite struct CalendarScheduleTests {
    @Test func dailyFiresLaterTodayThenTomorrow() {
        let schedule = CalendarSchedule(minutes: [0], hours: [9])
        #expect(schedule.nextFire(after: date(2026, 12, 12, 8, 30), in: toronto) == date(2026, 12, 12, 9))
        #expect(schedule.nextFire(after: date(2026, 12, 12, 9), in: toronto) == date(2026, 12, 13, 9))
    }

    @Test func nextFireIsStrictlyAfterEvenWithSeconds() {
        let schedule = CalendarSchedule(minutes: [0], hours: [9])
        #expect(schedule.nextFire(after: date(2026, 12, 12, 8, 59, 59), in: toronto) == date(2026, 12, 12, 9))
        #expect(schedule.nextFire(after: date(2026, 12, 12, 9, 0, 30), in: toronto) == date(2026, 12, 13, 9))
    }

    @Test func missingMinuteMeansEveryMinuteOfTheHour() {
        let schedule = CalendarSchedule(hours: [9])
        #expect(schedule.nextFire(after: date(2026, 12, 12, 9, 0), in: toronto) == date(2026, 12, 12, 9, 1))
        #expect(schedule.nextFire(after: date(2026, 12, 12, 9, 59), in: toronto) == date(2026, 12, 13, 9, 0))
    }

    @Test func emptyScheduleFiresEveryMinute() {
        #expect(CalendarSchedule().nextFire(after: date(2026, 12, 12, 9, 0), in: toronto) == date(2026, 12, 12, 9, 1))
    }

    @Test func weekdaySevenIsSunday() {
        let schedule = CalendarSchedule(minutes: [0], hours: [10], weekdays: [7])
        #expect(schedule.weekdays == [0])
        // Dec 12, 2026 is a Saturday.
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == date(2026, 12, 13, 10))
    }

    @Test func dayOrWeekdayMatches() {
        // Day 15 or Mondays: from Saturday Dec 12, Monday Dec 14 comes first, then Tuesday Dec 15.
        let schedule = CalendarSchedule(minutes: [0], hours: [0], days: [15], weekdays: [1])
        let first = schedule.nextFire(after: date(2026, 12, 12), in: toronto)
        #expect(first == date(2026, 12, 14))
        #expect(schedule.nextFire(after: first!, in: toronto) == date(2026, 12, 15))
    }

    @Test func monthSkipsAhead() {
        let schedule = CalendarSchedule(minutes: [30], hours: [6], days: [1], months: [3])
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == date(2027, 3, 1, 6, 30))
    }

    @Test func leapDayIsFoundYearsAhead() {
        let schedule = CalendarSchedule(minutes: [0], hours: [0], days: [29], months: [2])
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == date(2028, 2, 29))
    }

    @Test func impossibleDateNeverFires() {
        let schedule = CalendarSchedule(minutes: [0], hours: [0], days: [31], months: [4])
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == nil)
    }

    @Test func outOfRangeValuesAreDroppedAndNeverFire() {
        let schedule = CalendarSchedule(minutes: [0], hours: [25])
        #expect(schedule.isEmpty)
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == nil)
    }

    @Test func springForwardSkipsTheMissingTime() {
        // Mar 14, 2027: clocks jump from 02:00 to 03:00 in Toronto.
        let schedule = CalendarSchedule(minutes: [30], hours: [2])
        let expected = toronto.date(from: DateComponents(year: 2027, month: 3, day: 15, hour: 2, minute: 30))
        #expect(schedule.nextFire(after: date(2027, 3, 13, 12), in: toronto) == expected)
    }

    @Test func fallBackFiresOnce() {
        // Nov 7, 2027: 01:00-02:00 happens twice in Toronto.
        let schedule = CalendarSchedule(minutes: [30], hours: [1])
        let window = DateInterval(start: date(2027, 11, 7), end: date(2027, 11, 8))
        #expect(schedule.fires(in: window, calendar: toronto).count == 1)
    }

    @Test func firesListsEveryOccurrenceInWindow() {
        let schedule = CalendarSchedule(minutes: [0, 30])
        let window = DateInterval(start: date(2026, 12, 12, 9), end: date(2026, 12, 12, 11))
        #expect(
            schedule.fires(in: window, calendar: toronto) == [
                date(2026, 12, 12, 9), date(2026, 12, 12, 9, 30), date(2026, 12, 12, 10), date(2026, 12, 12, 10, 30),
            ])
    }

    @Test func firesRespectsLimit() {
        let window = DateInterval(start: date(2026, 12, 12), end: date(2026, 12, 13))
        #expect(CalendarSchedule().fires(in: window, calendar: toronto, limit: 10).count == 10)
    }

    @Test(arguments: [
        (CalendarSchedule(minutes: [0], hours: [9]), "Every day at 09:00"),
        (CalendarSchedule(minutes: [30], hours: [8], weekdays: [1]), "Mondays at 08:30"),
        (CalendarSchedule(minutes: [40]), "Every hour at :40"),
        (CalendarSchedule(minutes: [0]), "Every hour"),
        (CalendarSchedule(), "Every minute"),
        (CalendarSchedule(minutes: [0], weekdays: [0, 6]), "Every hour, Sundays and Saturdays"),
        (CalendarSchedule(hours: [3]), "Every day, every minute of hour 03"),
        (
            CalendarSchedule(minutes: [0], hours: [0], days: [1], months: [1]),
            "On day 1 of the month in January at 00:00"
        ),
        (CalendarSchedule(minutes: [0], hours: [25]), "Never (a value is out of range)"),
    ])
    func summary(schedule: CalendarSchedule, expected: String) {
        #expect(schedule.summary == expected)
    }
}
