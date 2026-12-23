import Testing

@testable import PeepingTomCore

@Suite struct KeepAwakeEditingTests {
    private let morning = TimeOfDay(hour: 8)
    private let evening = TimeOfDay(hour: 18)

    @Test(arguments: [
        ("18:00", 18, 0), ("18.30", 18, 30), ("1830", 18, 30), ("830", 8, 30), ("9", 9, 0), (" 07:05 ", 7, 5),
        ("0:00", 0, 0), ("23:59", 23, 59), ("6pm", 18, 0), ("12:15 AM", 0, 15),
    ])
    func readsTimesOnA24HourClock(text: String, hour: Int, minute: Int) {
        #expect(
            TimeOfDay(text, style: .twentyFourHour, replacing: evening) == TimeOfDay(hour: hour, minute: minute))
    }

    @Test(arguments: [
        ("6:00PM", 18, 0), ("6:30 p.m.", 18, 30), ("6p", 18, 0), ("12am", 0, 0), ("12:00PM", 12, 0),
        ("18:00", 18, 0), ("0:10", 0, 10),
    ])
    func readsTimesOnA12HourClock(text: String, hour: Int, minute: Int) {
        #expect(TimeOfDay(text, style: .twelveHour, replacing: morning) == TimeOfDay(hour: hour, minute: minute))
    }

    @Test func anHourWithoutAMOrPMStaysInItsHalfOfTheDay() {
        #expect(TimeOfDay("7:00", style: .twelveHour, replacing: evening) == TimeOfDay(hour: 19))
        #expect(TimeOfDay("7:00", style: .twelveHour, replacing: morning) == TimeOfDay(hour: 7))
        #expect(TimeOfDay("12", style: .twelveHour, replacing: evening) == TimeOfDay(hour: 12))
        #expect(TimeOfDay("12", style: .twelveHour, replacing: morning) == TimeOfDay(hour: 0))
        #expect(TimeOfDay("7:00", style: .twentyFourHour, replacing: evening) == TimeOfDay(hour: 7))
    }

    @Test(arguments: ["", "noon", "24:00", "12:60", "8:5", "13pm", "0am", "-1", "12345", "8:00 xm", "\u{0668}"])
    func refusesWhatIsNotATime(text: String) {
        for style in [ClockStyle.twentyFourHour, .twelveHour] {
            #expect(TimeOfDay(text, style: style, replacing: morning) == nil)
        }
    }

    @Test func everyTimeReadsBackAsItIsShown() {
        for style in [ClockStyle.twentyFourHour, .twelveHour] {
            for hour in 0..<24 {
                let time = TimeOfDay(hour: hour, minute: 5)
                #expect(TimeOfDay(style.time(time), style: style, replacing: morning) == time)
            }
        }
    }

    @Test func aDayTogglesOnAndOff() {
        var schedule = KeepAwakeSchedule(days: [.monday])
        schedule.toggle(.sunday)
        #expect(schedule.days == [.monday, .sunday])
        schedule.toggle(.monday)
        #expect(schedule.days == [.sunday])
    }

    @Test func daysAreNamedFromMonday() {
        #expect(Weekday.allCases.map(\.shortName) == ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        #expect(Weekday.wednesday.name == "Wednesday")
    }

    @Test func onlyAnEarlierEndIsTheNextDay() {
        #expect(!KeepAwakeSchedule(from: morning, to: evening).endsNextDay)
        #expect(KeepAwakeSchedule(from: evening, to: morning).endsNextDay)
        #expect(!KeepAwakeSchedule(from: morning, to: morning).endsNextDay)
    }
}
