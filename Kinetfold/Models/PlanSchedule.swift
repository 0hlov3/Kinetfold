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

    /// Every occurrence the pattern produces on or after `firstDay`, in date order and
    /// slot order. An occurrence's `orderInDay` is its slot's position among the slots
    /// of its day, times `DayOrdering.spacing`.
    func occurrences(from firstDay: LocalDate) -> [DesiredOccurrence] {
        guard validate().isEmpty else { return [] }
        let first = max(firstDay, startDay)
        guard first <= endDay else { return [] }

        // Group slots by (week, weekday) once instead of scanning them for every day,
        // in slot order. A slot's value is its position, spaced (`DayOrdering`).
        var slotsByDay: [Int: [Slot]] = [:]
        for slot in slots where slot.kind == .rest || slot.templateID != nil {
            slotsByDay[slot.weekIndex * 7 + slot.weekday.rawValue, default: []].append(slot)
        }
        for (key, daySlots) in slotsByDay {
            slotsByDay[key] = daySlots.sorted {
                ($0.orderInDay, $0.entryID.uuidString) < ($1.orderInDay, $1.entryID.uuidString)
            }.enumerated().map { position, slot in
                var spaced = slot
                spaced.orderInDay = position * DayOrdering.spacing
                return spaced
            }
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
    /// Cancelled by the user: kept, but no longer on the schedule.
    var isCancelled = false
}

/// An occurrence the pattern asks for that reconciliation cannot create or bring up to
/// date. Nothing is written for it; it is reported instead, and the next reconciliation
/// tries again.
nonisolated struct UnresolvedOccurrence: Hashable, Sendable {
    enum Reason: Hashable, Sendable {
        /// The slot's template cannot be read (for example, a newer app version wrote
        /// it), so there is no workout to copy.
        case unreadableTemplate(UUID)
    }

    var key: OccurrenceKey
    var reason: Reason
}

/// What reconciliation will do: the changes to apply, and the occurrences it cannot
/// produce.
nonisolated struct ReconciliationPlan: Hashable, Sendable {
    var actions: [ReconciliationAction] = []
    var unresolved: [UnresolvedOccurrence] = []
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
    /// - Order is relative: untouched occurrences keep their `orderInDay` values while
    ///   they are in the order of their slots (`DayOrdering.slotOrders`). Moving another
    ///   workout between them, or renumbering the day, does not make them out of date.
    static func actions(
        existing: [ExistingOccurrence], desired: [DesiredOccurrence], today: LocalDate
    ) -> [ReconciliationAction] {
        var existingByKey: [OccurrenceKey: ExistingOccurrence] = [:]
        for occurrence in existing where existingByKey[occurrence.key] == nil {
            existingByKey[occurrence.key] = occurrence
        }
        let desiredKeys = Set(desired.map(\.key))
        let orders = orders(of: desired.filter { $0.day >= today }, existing: existingByKey)

        var actions: [ReconciliationAction] = []
        for var occurrence in desired where occurrence.day >= today {
            occurrence.orderInDay = orders[occurrence.key] ?? occurrence.orderInDay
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

    /// The `orderInDay` of each desired occurrence that reconciliation may create or
    /// change: the untouched existing ones and the missing ones, day by day, in slot
    /// order. Occurrences the user changed are not part of it; they keep their values.
    private static func orders(
        of desired: [DesiredOccurrence], existing: [OccurrenceKey: ExistingOccurrence]
    ) -> [OccurrenceKey: Int] {
        var result: [OccurrenceKey: Int] = [:]
        // `desired` is sorted by day, then slot order.
        for (_, day) in Dictionary(grouping: desired, by: \.day) {
            let managed = day.sorted { $0.orderInDay < $1.orderInDay }.filter { occurrence in
                existing[occurrence.key].map(\.isUntouched) ?? true
            }
            let values = DayOrdering.slotOrders(
                existing: managed.map { existing[$0.key]?.orderInDay },
                fallback: managed.map(\.orderInDay))
            for (occurrence, value) in zip(managed, values) { result[occurrence.key] = value }
        }
        return result
    }

    /// The actions of `actions(existing:desired:today:)`, without the ones that would
    /// need a snapshot of a template that cannot be read.
    ///
    /// - A workout that would be created from an unreadable template is not created; it
    ///   is reported as unresolved.
    /// - An existing occurrence is never changed to a workout whose template cannot be
    ///   read: its stored snapshot stays as it is, and it is reported as unresolved.
    ///   Updates that keep the template (a new time or order) still apply, because they
    ///   do not touch the snapshot.
    /// - Nothing is removed because a template cannot be read: a slot whose template is
    ///   unreadable still asks for its occurrences, so they are never "no longer
    ///   desired".
    ///
    /// Running it again with the same inputs reports the same unresolved occurrences
    /// and applies nothing new, so it stays idempotent.
    static func plan(
        existing: [ExistingOccurrence], desired: [DesiredOccurrence], today: LocalDate,
        unreadableTemplateIDs: Set<UUID>
    ) -> ReconciliationPlan {
        let existingByID = Dictionary(
            existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func unreadable(_ occurrence: DesiredOccurrence) -> UUID? {
            guard occurrence.kind == .workout, let id = occurrence.templateID,
                unreadableTemplateIDs.contains(id)
            else { return nil }
            return id
        }

        var result = ReconciliationPlan()
        for action in actions(existing: existing, desired: desired, today: today) {
            switch action {
            case .create(let occurrence):
                if let templateID = unreadable(occurrence) {
                    result.unresolved.append(
                        .init(key: occurrence.key, reason: .unreadableTemplate(templateID)))
                    continue
                }
            case .update(let id, let occurrence):
                if let templateID = unreadable(occurrence), let current = existingByID[id],
                    current.kind != .workout || current.templateID != templateID
                {
                    result.unresolved.append(
                        .init(key: occurrence.key, reason: .unreadableTemplate(templateID)))
                    continue
                }
            case .remove:
                break
            }
            result.actions.append(action)
        }
        return result
    }
}

/// What a reconciliation changed, and what it could not produce.
nonisolated struct ReconciliationSummary: Hashable, Sendable {
    var created = 0
    var updated = 0
    var removed = 0
    var unresolved: [UnresolvedOccurrence] = []
}

/// What a plan change would do to the schedule, computed without writing anything. The
/// save runs the same computation against the store as it is then, so a preview and
/// the result of saving agree unless the store changed in between.
nonisolated struct PlanPreview: Hashable, Sendable {
    /// Every occurrence the pattern asks for from `today` on, in date order.
    var desired: [DesiredOccurrence]
    var reconciliation: ReconciliationPlan
    /// Occurrences from `today` on that do not match the pattern, or that the pattern no
    /// longer asks for, but stay as they are because the user changed them (moved,
    /// customized, skipped, or started). Cancelled ones are not listed: they are no
    /// longer on the schedule. Order within the day is not compared: it is relative, and
    /// the user may have arranged the day.
    var keptChangedByUser: [UUID]

    init(
        desired: [DesiredOccurrence], existing: [ExistingOccurrence], today: LocalDate,
        unreadableTemplateIDs: Set<UUID>
    ) {
        self.desired = desired
        reconciliation = OccurrenceReconciler.plan(
            existing: existing, desired: desired, today: today,
            unreadableTemplateIDs: unreadableTemplateIDs)
        let desiredByKey = Dictionary(
            desired.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        keptChangedByUser = existing.filter { occurrence in
            guard !occurrence.isUntouched, !occurrence.isCancelled, occurrence.day >= today
            else { return false }
            guard let wanted = desiredByKey[occurrence.key] else { return true }
            return wanted.day != occurrence.day || wanted.kind != occurrence.kind
                || wanted.time != occurrence.time || wanted.templateID != occurrence.templateID
        }.map(\.id)
    }

    var summary: ReconciliationSummary {
        var summary = ReconciliationSummary(unresolved: reconciliation.unresolved)
        for action in reconciliation.actions {
            switch action {
            case .create: summary.created += 1
            case .update: summary.updated += 1
            case .remove: summary.removed += 1
            }
        }
        return summary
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
