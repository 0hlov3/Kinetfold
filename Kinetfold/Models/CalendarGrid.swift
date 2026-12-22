import Foundation

/// The days the calendar shows: a week starting on the locale's first weekday, or a
/// month.
///
/// Only the display follows the locale. Plans keep the week start they were created
/// with (`PlanPattern.weekStart`), so changing the region never shifts a plan; it only
/// changes which day the calendar's rows start with.
nonisolated enum CalendarGrid {
    /// The first day of the week that contains `day`, for weeks starting on
    /// `firstWeekday`.
    static func weekStart(containing day: LocalDate, firstWeekday: ISOWeekday) -> LocalDate {
        let offset = (day.weekday.rawValue - firstWeekday.rawValue + 7) % 7
        return day.adding(days: -offset) ?? day
    }

    /// The seven days of the week that contains `day`, in display order.
    static func week(containing day: LocalDate, firstWeekday: ISOWeekday) -> [LocalDate] {
        let start = weekStart(containing: day, firstWeekday: firstWeekday)
        return (0..<7).compactMap { start.adding(days: $0) }
    }

    /// The same day of the week `weeks` weeks later (earlier, if negative).
    static func shift(_ day: LocalDate, weeks: Int) -> LocalDate {
        day.adding(days: weeks * 7) ?? day
    }

    /// The first and last day of the month that contains `day`.
    static func month(containing day: LocalDate) -> ClosedRange<LocalDate> {
        let first = LocalDate(year: day.year, month: day.month, day: 1) ?? day
        let nextMonth =
            day.month == 12
            ? LocalDate(year: day.year + 1, month: 1, day: 1)
            : LocalDate(year: day.year, month: day.month + 1, day: 1)
        let last = nextMonth?.adding(days: -1) ?? day
        return first...last
    }

    /// The days a month grid can show: the month with the partial weeks before and
    /// after it, which is up to six weeks.
    static func monthGrid(containing day: LocalDate, firstWeekday: ISOWeekday) -> ClosedRange<
        LocalDate
    > {
        let month = month(containing: day)
        let start = weekStart(containing: month.lowerBound, firstWeekday: firstWeekday)
        let lastWeekStart = weekStart(containing: month.upperBound, firstWeekday: firstWeekday)
        return start...(lastWeekStart.adding(days: 6) ?? month.upperBound)
    }
}

extension ISOWeekday {
    /// The first weekday of `calendar` (which follows the user's region, for example
    /// Sunday in the United States and Monday in Germany).
    nonisolated init(firstWeekdayOf calendar: Calendar) {
        self = ISOWeekday(calendarWeekday: calendar.firstWeekday) ?? .monday
    }
}
