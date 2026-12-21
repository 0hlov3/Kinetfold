import Foundation
import SwiftData

extension TrainingPlan {
    var startDay: LocalDate? { LocalDate(dayKey: startDayKey) }
    var endDay: LocalDate? { LocalDate(dayKey: endDayKey) }
    var weekStart: ISOWeekday? { ISOWeekday(rawValue: weekStartRaw) }

    /// The plan as plain values, or `nil` if a stored value is invalid.
    var pattern: PlanPattern? {
        guard let startDay, let endDay, let weekStart else { return nil }
        let slots = (entries ?? []).compactMap { entry -> PlanPattern.Slot? in
            guard let kind = OccurrenceKind(rawValue: entry.kindRaw),
                let weekday = ISOWeekday(rawValue: entry.isoWeekday)
            else { return nil }
            return PlanPattern.Slot(
                entryID: entry.id, kind: kind, weekIndex: entry.weekIndex, weekday: weekday,
                orderInDay: entry.orderInDay,
                time: entry.minuteOfDay.flatMap(LocalTime.init(minuteOfDay:)),
                templateID: entry.template?.id)
        }
        return PlanPattern(
            startDay: startDay, endDay: endDay, cycleLengthInWeeks: cycleLengthInWeeks,
            weekStart: weekStart, slots: slots)
    }

    // MARK: Creating

    /// Creates an empty plan. Add slots with `addWorkout` and `addRestDay`.
    @discardableResult
    static func create(
        name: String, from startDay: LocalDate, to endDay: LocalDate, cycleLengthInWeeks: Int = 1,
        weekStart: ISOWeekday = .monday, now: Date, in context: ModelContext
    ) throws -> TrainingPlan {
        let issues = PlanPattern(
            startDay: startDay, endDay: endDay, cycleLengthInWeeks: cycleLengthInWeeks,
            weekStart: weekStart, slots: []
        ).validate()
        guard issues.isEmpty else { throw SchedulingError.invalidPlan(issues) }
        return try context.commit {
            let plan = TrainingPlan(
                name: name, startDayKey: startDay.dayKey, endDayKey: endDay.dayKey,
                cycleLengthInWeeks: cycleLengthInWeeks, weekStartRaw: weekStart.rawValue,
                now: now)
            context.insert(plan)
            return plan
        }
    }

    // MARK: Editing the pattern
    //
    // Each change reconciles the schedule from `today` in the same transaction, so the
    // pattern and its occurrences never disagree in the store.

    /// Adds a workout slot after the slots already on that day.
    @discardableResult
    func addWorkout(
        _ template: WorkoutTemplate, weekIndex: Int = 0, on weekday: ISOWeekday,
        at time: LocalTime? = nil, today: LocalDate, now: Date, in context: ModelContext
    ) throws -> PlanEntry {
        try addEntry(
            kind: .workout, template: template, weekIndex: weekIndex, weekday: weekday, time: time,
            today: today, now: now, in: context)
    }

    /// Adds an explicit rest day slot. Workouts on the same day are kept.
    @discardableResult
    func addRestDay(
        weekIndex: Int = 0, on weekday: ISOWeekday, today: LocalDate, now: Date,
        in context: ModelContext
    ) throws -> PlanEntry {
        try addEntry(
            kind: .rest, template: nil, weekIndex: weekIndex, weekday: weekday, time: nil,
            today: today, now: now, in: context)
    }

    /// Replaces the template of a workout slot. Untouched future occurrences get a
    /// snapshot of the new template; everything else stays as it is.
    @discardableResult
    func changeTemplate(
        of entry: PlanEntry, to template: WorkoutTemplate, today: LocalDate, now: Date,
        in context: ModelContext
    ) throws -> ReconciliationSummary {
        try context.commit {
            entry.template = template
            return try reconcile(today: today, now: now, in: context)
        }
    }

    /// Removes a slot. Its untouched future occurrences are removed; past, moved,
    /// customized, skipped, cancelled, and started ones are kept.
    @discardableResult
    func removeEntry(
        _ entry: PlanEntry, today: LocalDate, now: Date, in context: ModelContext
    ) throws -> ReconciliationSummary {
        try context.commit {
            context.delete(entry)
            entries?.removeAll { $0.id == entry.id }
            return try reconcile(today: today, now: now, in: context)
        }
    }

    /// Changes the training period.
    @discardableResult
    func changePeriod(
        from startDay: LocalDate, to endDay: LocalDate, today: LocalDate, now: Date,
        in context: ModelContext
    ) throws -> ReconciliationSummary {
        try context.commit {
            startDayKey = startDay.dayKey
            endDayKey = endDay.dayKey
            return try reconcile(today: today, now: now, in: context)
        }
    }

    /// Brings the stored occurrences in line with the pattern from `today` on. Safe to
    /// run any number of times; see `OccurrenceReconciler` for the rules.
    @discardableResult
    func reconcileOccurrences(
        today: LocalDate, now: Date, in context: ModelContext
    ) throws -> ReconciliationSummary {
        try context.commit { try reconcile(today: today, now: now, in: context) }
    }

    // MARK: Helpers

    private func addEntry(
        kind: OccurrenceKind, template: WorkoutTemplate?, weekIndex: Int, weekday: ISOWeekday,
        time: LocalTime?, today: LocalDate, now: Date, in context: ModelContext
    ) throws -> PlanEntry {
        let order =
            ((entries ?? []).filter {
                $0.weekIndex == weekIndex && $0.isoWeekday == weekday.rawValue
            }
            .map(\.orderInDay).max() ?? -1) + 1
        return try context.commit {
            let entry = PlanEntry(
                kindRaw: kind.rawValue, weekIndex: weekIndex, isoWeekday: weekday.rawValue,
                orderInDay: order, minuteOfDay: time?.minuteOfDay)
            context.insert(entry)
            entry.plan = self
            entry.template = template
            _ = try reconcile(today: today, now: now, in: context)
            return entry
        }
    }

    /// Applies the reconciliation actions. Does not save: callers run it inside
    /// `ModelContext.commit`, so a failure part-way rolls everything back.
    ///
    /// The actions come from `currentPreview`, the same computation a preview shows,
    /// run against the store as it is now.
    func reconcile(
        today: LocalDate, now: Date, in context: ModelContext
    ) throws -> ReconciliationSummary {
        guard let pattern else { throw SchedulingError.invalidStoredValue }
        let issues = pattern.validate()
        guard issues.isEmpty else { throw SchedulingError.invalidPlan(issues) }
        updatedAt = now

        let templates = templatesByID
        let preview = currentPreview(
            desired: isArchived ? [] : pattern.occurrences(from: today), today: today,
            templates: templates)
        let occurrences = Dictionary(
            generatedOccurrences.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for action in preview.reconciliation.actions {
            switch action {
            case .create(let desired):
                let occurrence = ScheduledWorkout(
                    kindRaw: desired.kind.rawValue, dayKey: desired.day.dayKey,
                    orderInDay: desired.orderInDay, minuteOfDay: desired.time?.minuteOfDay,
                    now: now)
                occurrence.sourceEntryID = desired.entryID
                context.insert(occurrence)
                occurrence.plan = self
                try apply(desired, to: occurrence, templates: templates, now: now)
            case .update(let id, let desired):
                guard let occurrence = occurrences[id] else { continue }
                occurrence.kindRaw = desired.kind.rawValue
                occurrence.orderInDay = desired.orderInDay
                occurrence.minuteOfDay = desired.time?.minuteOfDay
                try apply(desired, to: occurrence, templates: templates, now: now)
            case .remove(let id):
                guard let occurrence = occurrences[id] else { continue }
                context.delete(occurrence)
            }
        }
        return preview.summary
    }

    /// What reconciling the plan's stored occurrences with `desired` would do.
    func currentPreview(
        desired: [DesiredOccurrence], today: LocalDate, templates: [UUID: WorkoutTemplate]
    ) -> PlanPreview {
        PlanPreview(
            desired: desired, existing: existingOccurrences, today: today,
            unreadableTemplateIDs: Self.unreadableIDs(in: templates))
    }

    /// The occurrences generated from the pattern. Occurrences added by hand have no
    /// entry and never take part in reconciliation.
    private var generatedOccurrences: [ScheduledWorkout] {
        (scheduledWorkouts ?? []).filter { $0.sourceEntryID != nil }
    }

    /// The generated occurrences as reconciliation sees them.
    ///
    /// An occurrence with an unreadable stored value (for example a kind written by a
    /// newer app version) still takes part, as touched: its key keeps the occurrence from
    /// being created a second time, and being touched, it is never changed or removed.
    private var existingOccurrences: [ExistingOccurrence] {
        generatedOccurrences.compactMap { occurrence -> ExistingOccurrence? in
            guard let entryID = occurrence.sourceEntryID,
                let originalDay = occurrence.originalDay ?? occurrence.day
            else { return nil }
            let isReadable = occurrence.kind != nil && occurrence.day != nil
            return ExistingOccurrence(
                id: occurrence.id, key: OccurrenceKey(entryID: entryID, originalDay: originalDay),
                day: occurrence.day ?? originalDay, kind: occurrence.kind ?? .workout,
                orderInDay: occurrence.orderInDay, time: occurrence.time,
                templateID: occurrence.template?.id ?? occurrence.sourceTemplateID,
                isUntouched: isReadable && occurrence.isUntouched,
                isCancelled: occurrence.planningStatus == .cancelled)
        }
    }

    /// The templates the plan's entries use, by ID.
    var templatesByID: [UUID: WorkoutTemplate] {
        Dictionary(
            (entries ?? []).compactMap(\.template).map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
    }

    static func unreadableIDs(in templates: [UUID: WorkoutTemplate]) -> Set<UUID> {
        Set(templates.values.filter { (try? $0.snapshot()) == nil }.map(\.id))
    }

    /// Gives an occurrence the snapshot its slot calls for.
    private func apply(
        _ desired: DesiredOccurrence, to occurrence: ScheduledWorkout,
        templates: [UUID: WorkoutTemplate], now: Date
    ) throws {
        if desired.kind == .rest {
            occurrence.template = nil
            occurrence.snapshotData = nil
            occurrence.sourceTemplateID = nil
            occurrence.sourceTemplateRevision = nil
            occurrence.updatedAt = now
        } else if let templateID = desired.templateID, let template = templates[templateID],
            occurrence.template?.id != templateID || occurrence.snapshotData == nil
        {
            try occurrence.takeSnapshot(of: template, now: now)
        }
    }
}
