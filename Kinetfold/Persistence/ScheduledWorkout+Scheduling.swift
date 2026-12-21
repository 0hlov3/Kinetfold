import Foundation
import SwiftData

/// Why a scheduling operation was refused.
nonisolated enum SchedulingError: Error, Hashable, Sendable {
    /// The operation needs a planned occurrence.
    case notPlanned(PlanningStatus)
    /// The occurrence has an in-progress or completed session, so its plan can no
    /// longer change.
    case alreadyStarted
    /// The operation needs a workout, not a rest day.
    case notAWorkout
    /// A stored day or enum value is not valid, so the occurrence is left alone.
    case invalidStoredValue
    case invalidPlan([ValidationIssue])
    /// A plan draft cannot be saved; nothing was written.
    case invalidDraft([PlanDraft.Issue])
    /// The day is not a valid last day for ending the plan early, or the plan has not
    /// started or has already ended (see `PlanPhase.lastDaysForEnding`).
    case invalidLastDay
    /// The plan is in progress, so it cannot be archived: end it first.
    case planInProgress
    /// The plan is archived, so it cannot be ended: restore it first.
    case planArchived
}

extension ScheduledWorkout {
    // MARK: Typed accessors

    var kind: OccurrenceKind? { OccurrenceKind(rawValue: kindRaw) }
    var planningStatus: PlanningStatus? { PlanningStatus(rawValue: statusRaw) }
    var day: LocalDate? { LocalDate(dayKey: dayKey) }
    var originalDay: LocalDate? { LocalDate(dayKey: originalDayKey) }
    var time: LocalTime? { minuteOfDay.flatMap(LocalTime.init(minuteOfDay:)) }

    /// The workout as scheduled. Throws if it is a rest day or unreadable; the stored
    /// bytes are never replaced because of a decoding error.
    func snapshot() throws(PayloadError) -> WorkoutSnapshot {
        try PayloadCoding.decode(WorkoutSnapshot.self, from: snapshotData)
    }

    /// Its position within its day; see `DayOrderKey`.
    var dayOrderKey: DayOrderKey {
        DayOrderKey(orderInDay: orderInDay, createdAt: createdAt, id: id)
    }

    var sessionStatuses: [SessionStatus] {
        (sessions ?? []).compactMap { SessionStatus(rawValue: $0.statusRaw) }
    }

    /// Whether an attempt is running or finished, which freezes the occurrence's plan.
    var hasStartedOrCompletedSession: Bool {
        sessionStatuses.contains { $0 == .inProgress || $0 == .completed }
    }

    /// Planned, never moved, never customized, never started. Only untouched
    /// occurrences are changed or removed automatically when a plan changes.
    var isUntouched: Bool {
        planningStatus == .planned && !isCustomized && !isRescheduled && (sessions ?? []).isEmpty
    }

    /// What the calendar shows; see `CalendarStatus` for the precedence rules.
    func calendarStatus(today: LocalDate) -> CalendarStatus? {
        guard let kind, let planningStatus, let day else { return nil }
        return CalendarStatus(
            kind: kind, planning: planningStatus, day: day, today: today,
            attempts: sessionStatuses)
    }

    // MARK: Scheduling

    /// Schedules `template` on `day`, after anything already scheduled that day. The
    /// occurrence gets its own snapshot of the template, so later template edits do not
    /// change it.
    @discardableResult
    static func schedule(
        _ template: WorkoutTemplate, on day: LocalDate, at time: LocalTime? = nil,
        plan: TrainingPlan? = nil, now: Date, in context: ModelContext
    ) throws -> ScheduledWorkout {
        try context.commit {
            let occurrence = ScheduledWorkout(
                kindRaw: OccurrenceKind.workout.rawValue, dayKey: day.dayKey,
                orderInDay: try nextOrder(on: day, in: context), minuteOfDay: time?.minuteOfDay,
                now: now)
            context.insert(occurrence)
            occurrence.plan = plan
            try occurrence.takeSnapshot(of: template, now: now)
            return occurrence
        }
    }

    /// Marks `day` as an explicit rest day. Workouts on that day are not affected.
    @discardableResult
    static func scheduleRestDay(
        on day: LocalDate, plan: TrainingPlan? = nil, now: Date, in context: ModelContext
    ) throws -> ScheduledWorkout {
        try context.commit {
            let occurrence = ScheduledWorkout(
                kindRaw: OccurrenceKind.rest.rawValue, dayKey: day.dayKey,
                orderInDay: try nextOrder(on: day, in: context), minuteOfDay: nil, now: now)
            context.insert(occurrence)
            occurrence.plan = plan
            return occurrence
        }
    }

    /// Moves this occurrence to another day or time, without changing anything else in
    /// the plan. It goes after the occurrences already on the target day.
    func reschedule(
        to newDay: LocalDate, at newTime: LocalTime?, now: Date, in context: ModelContext
    ) throws {
        try requireModifiable()
        try context.commit {
            if newDay.dayKey != dayKey {
                orderInDay = try Self.nextOrder(on: newDay, in: context)
                dayKey = newDay.dayKey
            }
            minuteOfDay = newTime?.minuteOfDay
            isRescheduled = true
            updatedAt = now
        }
    }

    /// Moves this occurrence to `position` (0 is first) among the occurrences of its day
    /// that are on the schedule.
    ///
    /// Only this occurrence is marked as moved by the user (rescheduled). Usually it is
    /// also the only one whose `orderInDay` changes; when the day has to be renumbered
    /// (`DayOrdering.move`), the others keep their order and stay as they were otherwise,
    /// so plan changes still reach the untouched ones. Cancelled occurrences and
    /// occurrences with a started or completed session cannot be moved.
    func move(toPosition position: Int, now: Date, in context: ModelContext) throws {
        guard let planningStatus else { throw SchedulingError.invalidStoredValue }
        guard planningStatus != .cancelled else { throw SchedulingError.notPlanned(.cancelled) }
        guard !hasStartedOrCompletedSession else { throw SchedulingError.alreadyStarted }
        let day = try sameDay(in: context)
        let changes = DayOrdering.move(
            id, toPosition: position,
            in: day.map { DayOrdering.Item(id: $0.id, orderInDay: $0.orderInDay) })
        guard !changes.isEmpty else { return }
        try context.commit {
            for occurrence in day {
                if let order = changes[occurrence.id] { occurrence.orderInDay = order }
            }
            isRescheduled = true
            updatedAt = now
        }
    }

    /// This occurrence's position among the occurrences of its day on the schedule, and
    /// how many there are.
    func positionInDay(in context: ModelContext) throws -> (position: Int, count: Int) {
        let day = try sameDay(in: context)
        return (day.firstIndex { $0.id == id } ?? 0, day.count)
    }

    /// The occurrences of this occurrence's day that are on the schedule (not
    /// cancelled), in display order. Includes this one.
    private func sameDay(in context: ModelContext) throws -> [ScheduledWorkout] {
        let key = dayKey
        let cancelled = PlanningStatus.cancelled.rawValue
        return try context.fetch(
            FetchDescriptor<ScheduledWorkout>(
                predicate: #Predicate { $0.dayKey == key && $0.statusRaw != cancelled })
        ).sorted { $0.dayOrderKey < $1.dayOrderKey }
    }

    /// Replaces this occurrence's workout with another one from the library, for this
    /// day only.
    ///
    /// The occurrence gets its own copy of `template`. One that came from a plan is
    /// marked customized, so the plan does not put its own workout back and changes to
    /// either template no longer reach it. One added by hand simply follows the new
    /// template from now on, as if it had been scheduled from it.
    func replace(with template: WorkoutTemplate, now: Date, in context: ModelContext) throws {
        try requireModifiable()
        guard kind == .workout else { throw SchedulingError.notAWorkout }
        _ = try template.snapshot()
        try context.commit {
            try takeSnapshot(of: template, now: now)
            if sourceEntryID != nil { isCustomized = true }
        }
    }

    /// Replaces the workout of this occurrence only. The template and other
    /// occurrences are not affected, and template changes no longer apply to it.
    func customize(_ workout: WorkoutSnapshot, now: Date, in context: ModelContext) throws {
        try requireModifiable()
        guard kind == .workout else { throw SchedulingError.notAWorkout }
        let data = try PayloadCoding.encode(try workout.validated())
        try context.commit {
            snapshotData = data
            isCustomized = true
            updatedAt = now
        }
    }

    /// The user decided not to do this workout.
    func skip(now: Date, in context: ModelContext) throws {
        try requireModifiable()
        try setPlanningStatus(.skipped, now: now, in: context)
    }

    /// Undoes `skip`.
    func unskip(now: Date, in context: ModelContext) throws {
        guard let planningStatus else { throw SchedulingError.invalidStoredValue }
        guard planningStatus == .skipped else { throw SchedulingError.notPlanned(planningStatus) }
        try setPlanningStatus(.planned, now: now, in: context)
    }

    /// Removes this occurrence from the schedule. It is kept as cancelled, so
    /// regenerating the plan does not bring it back, and its history stays intact.
    func cancel(now: Date, in context: ModelContext) throws {
        try requireModifiable()
        try setPlanningStatus(.cancelled, now: now, in: context)
    }

    // MARK: Helpers

    /// Copies `template` into this occurrence. Does not save.
    ///
    /// Setting one side of a relationship is enough: SwiftData updates the inverse
    /// (`template.scheduledWorkouts`) itself.
    func takeSnapshot(of template: WorkoutTemplate, now: Date) throws {
        snapshotData = try PayloadCoding.encode(try template.snapshot())
        self.template = template
        sourceTemplateID = template.id
        sourceTemplateRevision = template.contentRevision
        updatedAt = now
    }

    private func requireModifiable() throws(SchedulingError) {
        guard let planningStatus else { throw .invalidStoredValue }
        guard planningStatus == .planned else { throw .notPlanned(planningStatus) }
        guard !hasStartedOrCompletedSession else { throw .alreadyStarted }
    }

    private func setPlanningStatus(
        _ status: PlanningStatus, now: Date, in context: ModelContext
    ) throws {
        try context.commit {
            statusRaw = status.rawValue
            updatedAt = now
        }
    }

    /// The `orderInDay` after everything already on `day` (`DayOrdering.after`).
    static func nextOrder(on day: LocalDate, in context: ModelContext) throws -> Int {
        let key = day.dayKey
        var descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate { $0.dayKey == key },
            sortBy: [SortDescriptor(\.orderInDay, order: .reverse)])
        descriptor.fetchLimit = 1
        return DayOrdering.after(try context.fetch(descriptor).map(\.orderInDay))
    }
}
