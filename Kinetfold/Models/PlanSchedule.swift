import Foundation

/// Whether a plan slot or scheduled occurrence is a workout or an explicit rest day.
/// Raw values are persisted.
nonisolated enum OccurrenceKind: String, Codable, Sendable {
    case workout = "workout"
    /// An explicit rest day. Days without anything scheduled need no rest entry: an
    /// explicit one only marks a planned rest. It never removes or replaces workouts on
    /// the same day.
    case rest = "rest"
}

/// The repeating pattern of a training plan, as plain values.
///
/// **Cycle anchoring.** Cycle week 0 is the calendar week, starting on `weekStart`,
/// that contains `startDay`. If a plan with weeks starting on Monday begins on a
/// Thursday, cycle week 0 runs from the Monday before, and its Monday to Wednesday slots
/// produce nothing because they fall before the plan starts. The anchor is persisted with
/// the plan (`weekStart`), not taken from the locale, so changing the device's region
/// never shifts an existing plan.
nonisolated struct PlanPattern: Hashable, Sendable {
    struct Slot: Hashable, Sendable {
        var entryID: UUID
        var kind: OccurrenceKind
        var weekIndex: Int
        var weekday: ISOWeekday
        var orderInDay: Int
        var time: LocalTime?
        /// The template a workout slot uses. A workout slot without one (its template
        /// was deleted) produces no occurrences.
        var templateID: UUID?
    }

    var startDay: LocalDate
    var endDay: LocalDate
    var cycleLengthInWeeks: Int
    var weekStart: ISOWeekday
    var slots: [Slot]

    /// Two years, including a leap day.
    static let maximumLengthInDays = 731
    static let cycleLengthInWeeks = 1...52

    /// The first day of cycle week 0.
    var anchor: LocalDate {
        let offset = (startDay.weekday.rawValue - weekStart.rawValue + 7) % 7
        return startDay.adding(days: -offset) ?? startDay
    }

    /// The cycle week `day` falls in, `0..<cycleLengthInWeeks`.
    func weekIndex(of day: LocalDate) -> Int {
        let days = anchor.days(until: day)
        let weeks = days >= 0 ? days / 7 : (days - 6) / 7  // floor division
        let length = max(1, cycleLengthInWeeks)
        return (weeks % length + length) % length
    }

    func validate() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if endDay < startDay { issues.append(.init(.invertedRange)) }
        if startDay.days(until: endDay) + 1 > Self.maximumLengthInDays {
            issues.append(.init(.valueTooLarge))
        }
        if !Self.cycleLengthInWeeks.contains(cycleLengthInWeeks) {
            issues.append(.init(.repeatCountOutOfRange))
        }
        for slot in slots where !(0..<max(1, cycleLengthInWeeks)).contains(slot.weekIndex) {
            issues.append(.init(.repeatCountOutOfRange, at: slot.entryID))
        }
        return issues
    }

    /// Every occurrence the pattern produces on or after `firstDay`, in date order.
    func occurrences(from firstDay: LocalDate) -> [DesiredOccurrence] {
        guard validate().isEmpty else { return [] }
        let first = max(firstDay, startDay)
        guard first <= endDay else { return [] }

        // Group slots by (week, weekday) once instead of scanning them for every day.
        var slotsByDay: [Int: [Slot]] = [:]
        for slot in slots where slot.kind == .rest || slot.templateID != nil {
            slotsByDay[slot.weekIndex * 7 + slot.weekday.rawValue, default: []].append(slot)
        }

        var result: [DesiredOccurrence] = []
        for offset in 0...first.days(until: endDay) {
            guard let day = first.adding(days: offset) else { break }
            let key = weekIndex(of: day) * 7 + day.weekday.rawValue
            for slot in slotsByDay[key] ?? [] {
                result.append(
                    DesiredOccurrence(
                        entryID: slot.entryID, day: day, kind: slot.kind,
                        orderInDay: slot.orderInDay, time: slot.time, templateID: slot.templateID))
            }
        }
        return result.sorted { ($0.day, $0.orderInDay) < ($1.day, $1.orderInDay) }
    }
}

/// An occurrence the pattern says should exist.
nonisolated struct DesiredOccurrence: Hashable, Sendable {
    var entryID: UUID
    var day: LocalDate
    var kind: OccurrenceKind
    var orderInDay: Int
    var time: LocalTime?
    var templateID: UUID?

    var key: OccurrenceKey { OccurrenceKey(entryID: entryID, originalDay: day) }
}

/// Identifies "the occurrence of plan entry E on day D", even after it was moved to
/// another day. Like RECURRENCE-ID in iCalendar.
nonisolated struct OccurrenceKey: Hashable, Sendable {
    var entryID: UUID
    var originalDay: LocalDate
}

/// What reconciliation needs to know about an occurrence that already exists.
nonisolated struct ExistingOccurrence: Hashable, Sendable {
    var id: UUID
    var key: OccurrenceKey
    var day: LocalDate
    var kind: OccurrenceKind
    var orderInDay: Int
    var time: LocalTime?
    var templateID: UUID?
    /// Planned, never rescheduled or customized, and never started. Only untouched
    /// occurrences may be changed or removed automatically.
    var isUntouched: Bool
}

/// The changes that bring the stored occurrences in line with a plan's pattern.
nonisolated enum ReconciliationAction: Hashable, Sendable {
    case create(DesiredOccurrence)
    /// Bring an untouched occurrence in line with its slot (time, order, template).
    case update(id: UUID, to: DesiredOccurrence)
    case remove(id: UUID)
}

nonisolated enum OccurrenceReconciler {
    /// Computes the changes needed to match `desired`, touching only days from `today`.
    ///
    /// The rules, which make reconciliation safe and idempotent (running it twice gives
    /// the same result as running it once):
    /// - Occurrences before `today` are history: never created, changed, or removed.
    /// - A desired occurrence whose key already exists is never created again, whatever
    ///   happened to the existing one (rescheduled, skipped, cancelled, completed).
    /// - Only untouched occurrences are updated or removed.
    /// - Occurrences that do not come from the pattern (added by hand) are ignored.
    static func actions(
        existing: [ExistingOccurrence], desired: [DesiredOccurrence], today: LocalDate
    ) -> [ReconciliationAction] {
        var existingByKey: [OccurrenceKey: ExistingOccurrence] = [:]
        for occurrence in existing where existingByKey[occurrence.key] == nil {
            existingByKey[occurrence.key] = occurrence
        }
        let desiredKeys = Set(desired.map(\.key))

        var actions: [ReconciliationAction] = []
        for occurrence in desired where occurrence.day >= today {
            guard let current = existingByKey[occurrence.key] else {
                actions.append(.create(occurrence))
                continue
            }
            let isOutOfDate =
                current.kind != occurrence.kind || current.orderInDay != occurrence.orderInDay
                || current.time != occurrence.time || current.templateID != occurrence.templateID
            if current.isUntouched, current.day >= today, isOutOfDate {
                actions.append(.update(id: current.id, to: occurrence))
            }
        }
        for occurrence in existing
        where occurrence.isUntouched && occurrence.key.originalDay >= today
            && occurrence.day >= today && !desiredKeys.contains(occurrence.key)
        {
            actions.append(.remove(id: occurrence.id))
        }
        return actions
    }
}

// MARK: - Status

/// The planning state of a scheduled occurrence, owned by `ScheduledWorkout`.
/// Raw values are persisted.
nonisolated enum PlanningStatus: String, Codable, Sendable {
    case planned = "planned"
    /// The user decided not to do it.
    case skipped = "skipped"
    /// Removed from the schedule. Kept so regenerating the plan does not bring it back.
    case cancelled = "cancelled"
}

/// The execution state of a session, owned by `WorkoutSession`. Raw values are persisted.
nonisolated enum SessionStatus: String, Codable, Sendable {
    case inProgress = "inProgress"
    case completed = "completed"
    /// Abandoned. Kept as a record until the user deletes it.
    case cancelled = "cancelled"
}

/// What the calendar shows for one occurrence, derived from its planning state and its
/// session attempts. Never stored, so it cannot disagree with its sources.
nonisolated enum CalendarStatus: Hashable, Sendable {
    case planned
    case missed
    case skipped
    case cancelled
    case inProgress
    case completed
    case rest

    /// Derives the status. The first matching rule wins:
    /// 1. an in-progress attempt → `inProgress`
    /// 2. a completed attempt → `completed` (facts beat intentions)
    /// 3. planning state `cancelled` → `cancelled`
    /// 4. planning state `skipped` → `skipped`
    /// 5. a rest day → `rest`
    /// 6. planned and the day has passed → `missed`
    /// 7. otherwise → `planned`
    ///
    /// Abandoned (cancelled) attempts do not count; the occurrence can still be done.
    init(
        kind: OccurrenceKind, planning: PlanningStatus, day: LocalDate, today: LocalDate,
        attempts: [SessionStatus]
    ) {
        if attempts.contains(.inProgress) {
            self = .inProgress
        } else if attempts.contains(.completed) {
            self = .completed
        } else if planning == .cancelled {
            self = .cancelled
        } else if planning == .skipped {
            self = .skipped
        } else if kind == .rest {
            self = .rest
        } else if day < today {
            self = .missed
        } else {
            self = .planned
        }
    }
}

/// What a single day looks like, given the statuses of its occurrences.
nonisolated enum DayKind: Hashable, Sendable {
    /// Nothing scheduled. Not the same as a rest day.
    case free
    /// An explicit rest day with no workouts.
    case rest
    /// Workouts are scheduled. `alsoMarkedAsRest` flags an explicit rest day that also
    /// has workouts, for example after rescheduling one onto it; both are kept.
    case training(alsoMarkedAsRest: Bool)

    init(_ occurrences: [(kind: OccurrenceKind, status: CalendarStatus)]) {
        let visible = occurrences.filter { $0.status != .cancelled }
        let hasRest = visible.contains { $0.kind == .rest }
        let hasWorkout = visible.contains { $0.kind == .workout }
        switch (hasWorkout, hasRest) {
        case (true, let rest): self = .training(alsoMarkedAsRest: rest)
        case (false, true): self = .rest
        case (false, false): self = .free
        }
    }
}
