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
        #expect(schedule.summary() == expected)
    }
}

@Suite struct CalendarScheduleEdgeTests {
    @Test func insideTheRepeatedHourFindsTheSecondOccurrence() {
        // Nov 7, 2027 in Toronto: 01:00-01:59 EDT, then 01:00-01:59 EST.
        let secondOneTen = date(2027, 11, 7, 1, 10).addingTimeInterval(3_600)
        let next = CalendarSchedule(minutes: [30], hours: [1]).nextFire(after: secondOneTen, in: toronto)
        #expect(next == secondOneTen.addingTimeInterval(20 * 60))
    }

    @Test func everyMinuteWalksThroughTheRepeatedHour() {
        let window = DateInterval(start: date(2027, 11, 7, 0, 30), duration: 3 * 3_600)
        let fires = CalendarSchedule().fires(in: window, calendar: toronto, limit: 1_000)
        #expect(fires.count == 180)
        #expect(Set(fires).count == 180)
        #expect(zip(fires, fires.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func nonGregorianCalendarStillUsesGregorianDates() {
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = toronto.timeZone
        let schedule = CalendarSchedule(minutes: [0], hours: [9], days: [1], months: [1])
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: hebrew) == date(2027, 1, 1, 9))
    }

    @Test func dayAndWeekdayCanBeRequiredTogether() {
        // Odd days that are Mondays: Dec 21, 2026 is the first after Dec 12.
        let schedule = CalendarSchedule(
            minutes: [0], hours: [0], days: Array(stride(from: 1, through: 31, by: 2)), weekdays: [1],
            requiresDayAndWeekday: true
        )
        #expect(schedule.nextFire(after: date(2026, 12, 12), in: toronto) == date(2026, 12, 21))
    }

    @Test func summariesForTruncatedListsAndMonths() {
        #expect(CalendarSchedule(minutes: [0], months: [3]).summary() == "Every hour, in March")
        #expect(CalendarSchedule(minutes: [0], hours: [9], weekdays: Array(0...6)).summary() == "Every day at 09:00")
        #expect(
            CalendarSchedule(minutes: [0], hours: [9], days: [1], weekdays: Array(0...6)).summary()
                == "Every day at 09:00"
        )
        #expect(
            CalendarSchedule(minutes: [0], hours: [9], days: [1], weekdays: Array(0...6), requiresDayAndWeekday: true)
                .summary() == "On day 1 of the month at 09:00"
        )
        #expect(CalendarSchedule(minutes: [0], hours: [9], months: Array(1...12)).summary() == "Every day at 09:00")
        #expect(CalendarSchedule(minutes: [0], hours: [9], months: [3]).summary() == "Every day in March at 09:00")
        #expect(
            CalendarSchedule(minutes: [30], hours: [9], weekdays: [1, 2, 3, 4, 5]).summary()
                == "Mondays to Fridays at 09:30"
        )
        #expect(
            CalendarSchedule(minutes: [0], hours: [0], days: Array(1...8)).summary()
                == "On days 1 to 8 of the month at 00:00")
        #expect(
            CalendarSchedule(minutes: [0], hours: [0], days: Array(stride(from: 1, through: 15, by: 2))).summary()
                == "On days 1, 3, 5, 7, 9 and 3 others at 00:00"
        )
    }

    @Test func manySingleTimeEntriesMergeIntoAFewPhrases() {
        let entries =
            (12...23).map { CalendarSchedule(minutes: [0], hours: [$0], days: [1]) }
            + (2...4).flatMap { day in [12, 17, 22].map { CalendarSchedule(minutes: [0], hours: [$0], days: [day]) } }
            + (Array(5...10) + [16]).map { CalendarSchedule(minutes: [0], hours: [9], days: [$0]) }
        let merged = CalendarSchedule.merged(entries)
        #expect(
            merged.map { $0.summary() } == [
                "On day 1 of the month, hourly from 12:00 to 23:00",
                "On days 2 to 4 of the month at 12:00, 17:00 and 22:00",
                "On days 5 to 10 and 16 of the month at 09:00",
            ])
        let window = DateInterval(start: date(2026, 12, 1), end: date(2027, 2, 1))
        let fires = { (schedules: [CalendarSchedule]) in
            Set(schedules.flatMap { $0.fires(in: window, calendar: toronto, limit: 1_000) })
        }
        #expect(fires(merged) == fires(entries))
    }

    @Test func aWildcardAbsorbsTheSameScheduleWithAValue() {
        let merged = CalendarSchedule.merged([
            CalendarSchedule(minutes: [0], hours: [9]), CalendarSchedule(minutes: [0], hours: [9], days: [3]),
        ])
        #expect(merged == [CalendarSchedule(minutes: [0], hours: [9])])
    }

    @Test func otherTriggersKeepTheirPlaceAroundMergedCalendars() {
        let job = Job(
            label: "com.example.multi", source: .userAgent,
            triggers: [
                .calendar(CalendarSchedule(minutes: [0], hours: [9])), .atLoad,
                .calendar(CalendarSchedule(minutes: [0], hours: [17])),
            ])
        #expect(job.startSummary() == "Every day at 09:00 and 17:00 and when loaded")
    }

    @Test(arguments: [
        [
            CalendarSchedule(minutes: [0], hours: [9], weekdays: [1]),
            CalendarSchedule(minutes: [0], hours: [9], days: [3], weekdays: [1]),
        ],
        [
            CalendarSchedule(minutes: [0], hours: [9], days: [1]),
            CalendarSchedule(minutes: [0], hours: [9], days: [1], weekdays: [1]),
        ],
        [
            CalendarSchedule(minutes: [0], hours: [9], days: [3], weekdays: [1]),
            CalendarSchedule(minutes: [0], hours: [9], days: [4], weekdays: [1]),
        ],
        [
            CalendarSchedule(minutes: [0], hours: [9], weekdays: [1], requiresDayAndWeekday: true),
            CalendarSchedule(minutes: [0], hours: [9], days: [3], weekdays: [1], requiresDayAndWeekday: true),
        ],
    ])
    func mergingDayAndWeekdayKeepsTheSameFires(_ entries: [CalendarSchedule]) {
        let window = DateInterval(start: date(2026, 12, 1), end: date(2027, 6, 1))
        let fires = { (schedules: [CalendarSchedule]) in
            Set(schedules.flatMap { $0.fires(in: window, calendar: toronto, limit: 1_000) })
        }
        #expect(fires(CalendarSchedule.merged(entries)) == fires(entries))
    }
}
