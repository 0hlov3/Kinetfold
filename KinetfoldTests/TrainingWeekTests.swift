import Foundation
import Testing

@testable import Kinetfold

struct TrainingWeekTests {
    /// A fixed calendar so results do not depend on the machine's locale or time zone.
    private static func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private static let monday = 2
    private static let sunday = 1

    private static func date(
        _ year: Int, _ month: Int, _ day: Int, hour: Int = 12, in calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test func weekStartsOnTheCalendarsFirstWeekday() {
        let calendar = Self.calendar(firstWeekday: Self.monday)
        // Wednesday, 2026-12-16.
        let week = TrainingWeek(
            containing: Self.date(2026, 12, 16, in: calendar), calendar: calendar)

        #expect(week.firstDay == Self.date(2026, 12, 14, hour: 0, in: calendar))
        #expect(week.lastDay == Self.date(2026, 12, 20, hour: 0, in: calendar))
    }

    @Test func sundayBelongsToTheWeekBeforeWhenWeeksStartOnMonday() {
        let calendar = Self.calendar(firstWeekday: Self.monday)
        let sunday = Self.date(2026, 12, 20, hour: 23, in: calendar)
        let week = TrainingWeek(containing: sunday, calendar: calendar)

        #expect(week.firstDay == Self.date(2026, 12, 14, hour: 0, in: calendar))
        #expect(week.contains(sunday))
        #expect(!week.contains(Self.date(2026, 12, 21, hour: 0, in: calendar)))
    }

    @Test func sundayStartsTheWeekWhenWeeksStartOnSunday() {
        let calendar = Self.calendar(firstWeekday: Self.sunday)
        let week = TrainingWeek(
            containing: Self.date(2026, 12, 20, in: calendar), calendar: calendar)

        #expect(week.firstDay == Self.date(2026, 12, 20, hour: 0, in: calendar))
    }

    /// In Berlin, clocks go forward on 2026-03-29, so that week has only 167 hours.
    /// The week must still have seven days, each starting at midnight.
    @Test func weekSpanningDaylightSavingTransitionHasSevenMidnights() throws {
        let calendar = Self.calendar(firstWeekday: Self.monday)
        let week = TrainingWeek(
            containing: Self.date(2026, 3, 25, in: calendar), calendar: calendar)

        #expect(week.interval.duration == 167 * 60 * 60)
        #expect(week.days.count == 7)
        for day in week.days {
            #expect(calendar.component(.hour, from: day) == 0)
        }
        let lastDay = try #require(week.days.last)
        #expect(calendar.component(.day, from: lastDay) == 29)
    }
}
