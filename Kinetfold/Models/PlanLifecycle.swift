import Foundation

/// Where a plan's period stands relative to today.
nonisolated enum PlanPhase: Hashable, Sendable {
    /// Starts after today.
    case upcoming
    /// Today is within the period.
    case current
    /// The last day is before today.
    case ended

    init(startDay: LocalDate, endDay: LocalDate, today: LocalDate) {
        if today < startDay {
            self = .upcoming
        } else if endDay < today {
            self = .ended
        } else {
            self = .current
        }
    }

    /// Whether a plan in this phase may be archived. A plan in progress is ended first,
    /// so that an archived plan's period never reaches past the day it stopped.
    var allowsArchiving: Bool { self != .current }

    /// The last days a plan in progress may be given when the user ends it early.
    ///
    /// The earliest is yesterday, so the period never ends before days that may already
    /// have been trained on, and never before the start day, so the period stays valid.
    /// `nil` for a plan that has not started (archive it instead: there is no valid
    /// period to end it with) or that has already ended.
    static func lastDaysForEnding(
        startDay: LocalDate, endDay: LocalDate, today: LocalDate
    ) -> ClosedRange<LocalDate>? {
        guard PlanPhase(startDay: startDay, endDay: endDay, today: today) == .current else {
            return nil
        }
        let yesterday = today.adding(days: -1) ?? today
        return max(startDay, yesterday)...endDay
    }
}

/// The order of the occurrences within one day.
///
/// `orderInDay` is the canonical order; the user sets it. Times never reorder workouts
/// by themselves. Equal values happen, for example when two plans schedule their first
/// workout on the same day; they are ordered by creation, then by ID, so the order is
/// the same on every launch.
nonisolated struct DayOrderKey: Comparable, Sendable {
    var orderInDay: Int
    var createdAt: Date
    var id: UUID

    static func < (lhs: DayOrderKey, rhs: DayOrderKey) -> Bool {
        if lhs.orderInDay != rhs.orderInDay { return lhs.orderInDay < rhs.orderInDay }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

extension LocalDate {
    /// The instant the next day begins in `timeZone`, after `date`.
    ///
    /// Usually the next midnight. Where a daylight saving transition skips midnight, it
    /// is the first instant of the next day that exists.
    nonisolated static func startOfNextDay(after date: Date, in timeZone: TimeZone) -> Date {
        let today = LocalDate(date, in: timeZone)
        guard let tomorrow = today.adding(days: 1) else {
            preconditionFailure("\(today) is the last supported day")
        }
        return tomorrow.startOfDay(in: timeZone)
    }
}
