import Foundation
import Testing

@testable import Kinetfold

/// The days the calendar shows, for a region's first weekday.
struct CalendarGridTests {
    private func firstWeekday(_ identifier: String) -> ISOWeekday {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: identifier)
        return ISOWeekday(firstWeekdayOf: calendar)
    }

    @Test func regionsDecideTheFirstWeekday() {
        #expect(firstWeekday("en_US") == .sunday)
        #expect(firstWeekday("de_DE") == .monday)
        #expect(firstWeekday("en_GB") == .monday)
    }

    @Test func weeksStartOnTheFirstWeekday() {
        let monday = Fixture.date(2026, 12, 21)
        let american = CalendarGrid.week(containing: monday, firstWeekday: .sunday)
        #expect(american.first == Fixture.date(2026, 12, 20))
        #expect(american.last == Fixture.date(2026, 12, 26))
        let german = CalendarGrid.week(containing: monday, firstWeekday: .monday)
        #expect(german.first == monday)
        #expect(german.last == Fixture.date(2026, 12, 27))
        // A Sunday is the last day of a German week and the first of an American one.
        let sunday = Fixture.date(2026, 12, 27)
        #expect(CalendarGrid.weekStart(containing: sunday, firstWeekday: .monday) == monday)
        #expect(CalendarGrid.weekStart(containing: sunday, firstWeekday: .sunday) == sunday)
    }

    @Test func weeksCrossMonthsAndYears() {
        let week = CalendarGrid.week(containing: Fixture.date(2026, 12, 31), firstWeekday: .monday)
        #expect(
            week.map(\.dayKey) == [
                20_261_228, 20_261_229, 20_261_230, 20_261_231, 20_270_101, 20_270_102, 20_270_103,
            ])
        #expect(
            CalendarGrid.shift(Fixture.date(2026, 12, 28), weeks: 1) == Fixture.date(2027, 1, 4))
        #expect(
            CalendarGrid.shift(Fixture.date(2027, 1, 4), weeks: -1) == Fixture.date(2026, 12, 28))
    }

    /// Days are civil dates, so weeks with a daylight saving transition have seven days
    /// like any other, whatever the time zone.
    @Test func weeksWithDaylightSavingTransitionsHaveSevenDays() {
        for day in [
            Fixture.date(2027, 3, 28), Fixture.date(2027, 10, 31), Fixture.date(2027, 3, 14),
        ] {
            for first in [ISOWeekday.monday, .sunday] {
                let week = CalendarGrid.week(containing: day, firstWeekday: first)
                #expect(week.count == 7)
                #expect(week[0].days(until: week[6]) == 6)
                #expect(Set(week.map(\.weekday)).count == 7)
            }
        }
    }

    @Test func monthsAndTheirGrids() {
        #expect(
            CalendarGrid.month(containing: Fixture.date(2028, 2, 10))
                == Fixture.date(2028, 2, 1)...Fixture.date(2028, 2, 29))
        #expect(
            CalendarGrid.month(containing: Fixture.date(2026, 12, 21))
                == Fixture.date(2026, 12, 1)...Fixture.date(2026, 12, 31))
        // December 2026 starts on a Tuesday and ends on a Thursday.
        #expect(
            CalendarGrid.monthGrid(containing: Fixture.date(2026, 12, 21), firstWeekday: .monday)
                == Fixture.date(2026, 11, 30)...Fixture.date(2027, 1, 3))
        #expect(
            CalendarGrid.monthGrid(containing: Fixture.date(2026, 12, 21), firstWeekday: .sunday)
                == Fixture.date(2026, 11, 29)...Fixture.date(2027, 1, 2))
    }
}
