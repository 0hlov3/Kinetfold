import Foundation
import Testing

@testable import Kinetfold

struct LocalDateTests {
    @Test func rejectsDaysThatDoNotExist() {
        #expect(LocalDate(year: 2026, month: 2, day: 29) == nil)
        #expect(LocalDate(year: 2028, month: 2, day: 29) != nil)
        #expect(LocalDate(year: 1900, month: 2, day: 29) == nil)
        #expect(LocalDate(year: 2000, month: 2, day: 29) != nil)
        #expect(LocalDate(year: 2026, month: 4, day: 31) == nil)
        #expect(LocalDate(year: 2026, month: 13, day: 1) == nil)
        #expect(LocalDate(year: 2026, month: 0, day: 1) == nil)
        #expect(LocalDate(year: 0, month: 1, day: 1) == nil)
        #expect(LocalDate(year: 10_000, month: 1, day: 1) == nil)
    }

    @Test func dayKeyRoundTripsAndRejectsInvalidKeys() {
        let date = Fixture.date(2026, 12, 21)
        #expect(date.dayKey == 20_261_221)
        #expect(LocalDate(dayKey: 20_261_221) == date)
        #expect(LocalDate(dayKey: 20_260_230) == nil)
        #expect(LocalDate(dayKey: 0) == nil)
        #expect(LocalDate(dayKey: -20_261_221) == nil)
        #expect(LocalDate(dayKey: 2_026_122) == nil)
    }

    @Test func dayKeysSortLikeDates() {
        let dates = [
            Fixture.date(2027, 1, 1), Fixture.date(2026, 12, 31), Fixture.date(2026, 2, 1),
        ]
        #expect(dates.sorted() == dates.sorted { $0.dayKey < $1.dayKey })
    }

    @Test func arithmeticCrossesMonthsYearsAndLeapDays() {
        #expect(Fixture.date(2026, 12, 31).adding(days: 1) == Fixture.date(2027, 1, 1))
        #expect(Fixture.date(2028, 2, 28).adding(days: 1) == Fixture.date(2028, 2, 29))
        #expect(Fixture.date(2026, 3, 1).adding(days: -1) == Fixture.date(2026, 2, 28))
        #expect(Fixture.date(2026, 1, 1).days(until: Fixture.date(2027, 1, 1)) == 365)
        #expect(Fixture.date(2028, 1, 1).days(until: Fixture.date(2029, 1, 1)) == 366)
        #expect(LocalDate(daysSinceEpoch: 0) == Fixture.date(1970, 1, 1))
        #expect(Fixture.date(9999, 12, 31).adding(days: 1) == nil)
    }

    @Test func weekdaysAreISO() {
        #expect(Fixture.date(1970, 1, 1).weekday == .thursday)
        #expect(Fixture.date(2026, 12, 21).weekday == .monday)
        #expect(Fixture.date(2026, 12, 20).weekday == .sunday)
        #expect(Fixture.date(1969, 12, 29).weekday == .monday)
    }

    @Test func weekdayMatchesFoundationForEveryDayOf2026() {
        let calendar = Calendar.gregorian(in: Fixture.berlin)
        var day = Fixture.date(2026, 1, 1)
        while day.year == 2026 {
            let foundation = calendar.component(.weekday, from: day.startOfDay(in: Fixture.berlin))
            #expect(day.weekday == ISOWeekday(calendarWeekday: foundation), "\(day)")
            day = day.adding(days: 1)!
        }
    }

    @Test func calendarWeekdayConversion() {
        #expect(ISOWeekday(calendarWeekday: 1) == .sunday)
        #expect(ISOWeekday(calendarWeekday: 2) == .monday)
        #expect(ISOWeekday(calendarWeekday: 7) == .saturday)
        #expect(ISOWeekday(calendarWeekday: 8) == nil)
        for weekday in ISOWeekday.allCases {
            #expect(ISOWeekday(calendarWeekday: weekday.calendarWeekday) == weekday)
        }
    }

    /// The same instant falls on different civil dates in different time zones.
    @Test func sameInstantIsOnDifferentDaysInDifferentTimeZones() {
        let instant = Fixture.instant(2026, 12, 20, 23, 30, in: Fixture.berlin)
        #expect(LocalDate(instant, in: Fixture.berlin) == Fixture.date(2026, 12, 20))
        #expect(LocalDate(instant, in: Fixture.auckland) == Fixture.date(2026, 12, 21))
        #expect(LocalDate(instant, in: Fixture.losAngeles) == Fixture.date(2026, 12, 20))
    }

    /// Persisted dates never depend on the user's calendar: a Buddhist or Japanese
    /// calendar setting must not change the year that is stored.
    @Test func conversionIsGregorianRegardlessOfCalendarSetting() {
        let instant = Fixture.instant(2026, 6, 15, 12)
        #expect(LocalDate(instant, in: Fixture.berlin) == Fixture.date(2026, 6, 15))
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = Fixture.berlin
        #expect(buddhist.component(.year, from: instant) == 2569)
    }

    @Test func startOfDayAcrossDaylightSavingTransitions() {
        let calendar = Calendar.gregorian(in: Fixture.berlin)
        for day in [Fixture.date(2026, 3, 29), Fixture.date(2026, 10, 25)] {
            let start = day.startOfDay(in: Fixture.berlin)
            #expect(calendar.component(.hour, from: start) == 0)
            #expect(LocalDate(start, in: Fixture.berlin) == day)
        }
        // 29 March has 23 hours, 25 October 25.
        let march = Fixture.date(2026, 3, 29)
        #expect(
            march.adding(days: 1)!.startOfDay(in: Fixture.berlin).timeIntervalSince(
                march.startOfDay(in: Fixture.berlin)) == 23 * 3600)
        let october = Fixture.date(2026, 10, 25)
        #expect(
            october.adding(days: 1)!.startOfDay(in: Fixture.berlin).timeIntervalSince(
                october.startOfDay(in: Fixture.berlin)) == 25 * 3600)
    }

    /// In Santiago, clocks jump from 00:00 to 01:00 on 6 September 2026: midnight does
    /// not exist, so the day starts at 01:00.
    @Test func startOfDayWhenMidnightDoesNotExist() throws {
        let santiago = try #require(TimeZone(identifier: "America/Santiago"))
        let day = Fixture.date(2026, 9, 6)
        let start = day.startOfDay(in: santiago)
        #expect(LocalDate(start, in: santiago) == day)
        #expect(Calendar.gregorian(in: santiago).component(.hour, from: start) == 1)
    }

    @Test func localTimeValidation() {
        #expect(LocalTime(minuteOfDay: -1) == nil)
        #expect(LocalTime(minuteOfDay: 1440) == nil)
        #expect(LocalTime(hour: 24, minute: 0) == nil)
        #expect(LocalTime(hour: 7, minute: 30)?.minuteOfDay == 450)
    }

    @Test func floatingTimeKeepsWallClockInEachTimeZone() {
        let time = LocalTime(hour: 7, minute: 0)!
        let day = Fixture.date(2026, 12, 21)
        for zone in [Fixture.berlin, Fixture.losAngeles, Fixture.auckland] {
            let instant = time.resolved(on: day, in: zone)
            let components = Calendar.gregorian(in: zone).dateComponents(
                [.year, .month, .day, .hour, .minute], from: instant)
            #expect(
                components == DateComponents(year: 2026, month: 12, day: 21, hour: 7, minute: 0))
        }
    }

    /// 02:30 does not exist in Berlin on 29 March 2026; it moves forward to 03:30 CEST.
    @Test func nonexistentTimeMovesForwardByTheGap() {
        let resolved = LocalTime(hour: 2, minute: 30)!.resolved(
            on: Fixture.date(2026, 3, 29), in: Fixture.berlin)
        #expect(resolved == Fixture.instant(2026, 3, 29, 3, 30))
        #expect(resolved == Date(timeIntervalSince1970: 1_774_747_800))  // 01:30 UTC
    }

    /// 02:30 happens twice in Berlin on 25 October 2026; the first one (CEST) is used.
    @Test func ambiguousTimeResolvesToFirstOccurrence() {
        let resolved = LocalTime(hour: 2, minute: 30)!.resolved(
            on: Fixture.date(2026, 10, 25), in: Fixture.berlin)
        #expect(resolved == Date(timeIntervalSince1970: 1_792_888_200))  // 00:30 UTC
    }
}
