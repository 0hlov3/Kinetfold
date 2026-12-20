import Foundation

/// A day in the proleptic Gregorian calendar, without a time of day or a time zone: a
/// "civil date", like `2026-12-21`.
///
/// Scheduled workouts happen on a day, not at an instant. A workout planned for
/// 21 December stays on 21 December when the user travels to another time zone, and a
/// daylight saving transition cannot move it to another day, because it is never
/// converted to an instant for storage.
///
/// Persisted semantics are always Gregorian, independent of the user's calendar setting.
/// Formatting for display is a separate concern: convert with `startOfDay(in:)` and use a
/// `FormatStyle`, which follows the user's locale and calendar.
///
/// SwiftData stores the date as an integer `dayKey` (`20261221`): it sorts and compares
/// correctly, and `#Predicate` can filter on it with plain integer comparisons.
nonisolated struct LocalDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    /// The supported years. Four-digit years keep `dayKey` unambiguous.
    static let supportedYears = 1...9999

    /// Creates a date, or returns `nil` if the components do not name a real day,
    /// such as 30 February or month 13.
    init?(year: Int, month: Int, day: Int) {
        guard Self.supportedYears.contains(year), (1...12).contains(month),
            (1...Self.numberOfDays(inMonth: month, year: year)).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Decodes a persisted `yyyymmdd` integer, or returns `nil` if it is not a valid date.
    init?(dayKey: Int) {
        guard dayKey > 0 else { return nil }
        self.init(year: dayKey / 10_000, month: dayKey / 100 % 100, day: dayKey % 100)
    }

    /// The persisted form, `yyyymmdd`.
    var dayKey: Int { year * 10_000 + month * 100 + day }

    /// The day on which `date` falls in `timeZone`.
    ///
    /// The same instant can be on different days in different time zones: 23:30 in Berlin
    /// is already the next day in Tokyo.
    init(_ date: Date, in timeZone: TimeZone) {
        let components = Calendar.gregorian(in: timeZone).dateComponents(
            [.year, .month, .day], from: date)
        guard let year = components.year, let month = components.month,
            let day = components.day, let date = LocalDate(year: year, month: month, day: day)
        else {
            preconditionFailure("\(date) is outside the supported range of years")
        }
        self = date
    }

    // MARK: Arithmetic

    /// The number of days since 1970-01-01 (negative before it).
    ///
    /// Day arithmetic uses this integer count instead of `Calendar`, so it is exact and
    /// unaffected by daylight saving time or the user's settings. The conversion is
    /// Howard Hinnant's `days_from_civil` algorithm.
    var daysSinceEpoch: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// The inverse of `daysSinceEpoch`, or `nil` outside the supported years.
    init?(daysSinceEpoch: Int) {
        let z = daysSinceEpoch + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra =
            (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let mp = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * mp + 2) / 5 + 1
        let month = mp < 10 ? mp + 3 : mp - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        self.init(year: year, month: month, day: day)
    }

    /// The date `days` days later (or earlier, if negative), or `nil` outside the
    /// supported years.
    func adding(days: Int) -> LocalDate? {
        LocalDate(daysSinceEpoch: daysSinceEpoch + days)
    }

    /// The number of days from this date to `other`; negative if `other` is earlier.
    func days(until other: LocalDate) -> Int {
        other.daysSinceEpoch - daysSinceEpoch
    }

    /// The day of the week. 1970-01-01 was a Thursday.
    var weekday: ISOWeekday {
        let index = ((daysSinceEpoch + 3) % 7 + 7) % 7  // 0 = Monday
        return ISOWeekday(rawValue: index + 1)!
    }

    // MARK: Conversion to instants

    /// The first instant of this day in `timeZone`.
    ///
    /// Usually midnight. In time zones whose daylight saving transition skips midnight,
    /// the day starts at the first instant that exists, for example 01:00.
    func startOfDay(in timeZone: TimeZone) -> Date {
        let calendar = Calendar.gregorian(in: timeZone)
        // Noon exists on every day, so it is a safe starting point for `startOfDay`.
        let noon = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = calendar.date(from: noon) else {
            preconditionFailure("\(self) cannot be represented as a Date")
        }
        return calendar.startOfDay(for: date)
    }

    // MARK: Comparable, description

    static func < (lhs: LocalDate, rhs: LocalDate) -> Bool { lhs.dayKey < rhs.dayKey }

    /// ISO 8601, for logs and test output. Not for display: use a `FormatStyle`.
    var description: String {
        let paddedYear = String(repeating: "0", count: max(0, 4 - String(year).count))
        return "\(paddedYear)\(year)-\(month < 10 ? "0" : "")\(month)-\(day < 10 ? "0" : "")\(day)"
    }

    private static func numberOfDays(inMonth month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            return isLeapYear ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}

/// A day of the week, numbered as in ISO 8601: Monday is 1, Sunday is 7.
///
/// `Calendar.weekday` numbers Sunday as 1 regardless of locale, which is easy to get
/// wrong. Kinetfold persists only this type and converts in one place.
nonisolated enum ISOWeekday: Int, CaseIterable, Sendable, Comparable {
    case monday = 1
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday
    case sunday

    /// Converts `Calendar.weekday` (1 = Sunday … 7 = Saturday).
    init?(calendarWeekday: Int) {
        guard (1...7).contains(calendarWeekday) else { return nil }
        self.init(rawValue: (calendarWeekday + 5) % 7 + 1)
    }

    /// The value `Calendar.weekday` uses for this day.
    var calendarWeekday: Int { rawValue % 7 + 1 }

    static func < (lhs: ISOWeekday, rhs: ISOWeekday) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A wall-clock time of day without a date or time zone, such as 07:00.
///
/// Planned times are *floating*: 07:00 means 07:00 in whatever time zone the device is
/// in on that day. A planned workout keeps its local time when the user travels.
nonisolated struct LocalTime: Hashable, Comparable, Sendable {
    /// Minutes since midnight, `0..<1440`. This is the persisted form.
    let minuteOfDay: Int

    init?(minuteOfDay: Int) {
        guard (0..<1440).contains(minuteOfDay) else { return nil }
        self.minuteOfDay = minuteOfDay
    }

    init?(hour: Int, minute: Int) {
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        self.minuteOfDay = hour * 60 + minute
    }

    var hour: Int { minuteOfDay / 60 }
    var minute: Int { minuteOfDay % 60 }

    /// The instant this wall-clock time denotes on `date` in `timeZone`.
    ///
    /// Daylight saving transitions are resolved deterministically:
    /// - **Nonexistent times** (clocks jump forward, e.g. 02:30 in Berlin on the last
    ///   Sunday of March) move forward by the length of the gap: 02:30 becomes 03:30.
    /// - **Ambiguous times** (clocks go back, e.g. 02:30 in Berlin on the last Sunday of
    ///   October happens twice) resolve to the *first* occurrence, in summer time.
    func resolved(on date: LocalDate, in timeZone: TimeZone) -> Date {
        let calendar = Calendar.gregorian(in: timeZone)
        let dayStart = date.startOfDay(in: timeZone)
        let match = calendar.nextDate(
            after: dayStart.addingTimeInterval(-1),
            matching: DateComponents(hour: hour, minute: minute, second: 0),
            matchingPolicy: .nextTimePreservingSmallerComponents,
            repeatedTimePolicy: .first,
            direction: .forward)
        // `nextDate` finds a match for every valid hour and minute. The fallback only
        // exists so this function never traps.
        return match ?? dayStart.addingTimeInterval(TimeInterval(minuteOfDay * 60))
    }

    static func < (lhs: LocalTime, rhs: LocalTime) -> Bool { lhs.minuteOfDay < rhs.minuteOfDay }
}

extension Calendar {
    /// A Gregorian calendar in `timeZone`. Locale-dependent settings such as the first
    /// weekday do not affect the conversions it is used for.
    nonisolated static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
