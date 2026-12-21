import Foundation
import SwiftData

/// What saving a plan draft did.
nonisolated struct PlanSaveResult {
    let plan: TrainingPlan
    let summary: ReconciliationSummary
}

/// The outcome of reconciling every active plan, for example when a new day begins.
nonisolated struct ActivePlansReconciliation {
    struct Failure: Identifiable {
        let planID: UUID
        let planName: String
        let error: any Error

        var id: UUID { planID }
    }

    var reconciledPlanIDs: [UUID] = []
    /// Occurrences that could not be generated, by plan.
    var unresolved: [UUID: [UnresolvedOccurrence]] = [:]
    /// Plans whose reconciliation failed. Each plan is reconciled in its own
    /// transaction, so a failure leaves that plan's schedule as it was and does not
    /// affect the others.
    var failures: [Failure] = []
}

extension PlanDraft {
    /// A draft of a stored plan, or `nil` if the plan's stored period or week start
    /// cannot be read.
    ///
    /// Entries whose stored values cannot be read (written by a newer app version) are
    /// left out of the draft; saving the draft keeps them as they are.
    init?(_ plan: TrainingPlan) {
        guard let startDay = plan.startDay, let endDay = plan.endDay,
            let weekStart = plan.weekStart
        else { return nil }
        let slots = (plan.entries ?? [])
            .filter(\.isReadable)
            .sorted {
                ($0.weekIndex, $0.isoWeekday, $0.orderInDay, $0.id.uuidString) < (
                    $1.weekIndex, $1.isoWeekday, $1.orderInDay, $1.id.uuidString
                )
            }
            .compactMap { entry -> Slot? in
                guard let kind = OccurrenceKind(rawValue: entry.kindRaw),
                    let weekday = ISOWeekday(rawValue: entry.isoWeekday)
                else { return nil }
                return Slot(
                    id: entry.id, kind: kind, weekIndex: entry.weekIndex, weekday: weekday,
                    time: entry.minuteOfDay.flatMap(LocalTime.init(minuteOfDay:)),
                    templateID: kind == .workout ? entry.template?.id : nil)
            }
        self.init(
            name: plan.name, notes: plan.notes, startDay: startDay, endDay: endDay,
            cycleLengthInWeeks: plan.cycleLengthInWeeks, weekStart: weekStart, slots: slots)
    }
}

extension PlanEntry {
    /// Whether this app can read the entry's kind and weekday.
    var isReadable: Bool {
        OccurrenceKind(rawValue: kindRaw) != nil && ISOWeekday(rawValue: isoWeekday) != nil
    }
}

extension TrainingPlan {
    func phase(today: LocalDate) -> PlanPhase? {
        guard let startDay, let endDay else { return nil }
        return PlanPhase(startDay: startDay, endDay: endDay, today: today)
    }

    // MARK: Drafts

    /// What saving `draft` would do, without writing anything. Pass the plan the draft
    /// edits, or `nil` for a new plan.
    ///
    /// `save` runs the same computation again against the store as it is then, so the
    /// result of saving matches this preview unless the store changed in between.
    static func preview(
        _ draft: PlanDraft, of plan: TrainingPlan?, today: LocalDate, in context: ModelContext
    ) throws -> PlanPreview {
        let templates = try templates(for: draft, in: context)
        let unreadable = unreadableIDs(in: templates)
        guard let plan else {
            return PlanPreview(
                desired: draft.pattern.occurrences(from: today), existing: [], today: today,
                unreadableTemplateIDs: unreadable)
        }
        return plan.currentPreview(
            desired: plan.isArchived ? [] : draft.pattern.occurrences(from: today), today: today,
            templates: templates)
    }

    /// Saves `draft` as a new plan (`plan` is `nil`) or as the new state of `plan`, and
    /// reconciles the schedule, all in one transaction.
    ///
    /// Entries are matched to slots by ID: existing entries are updated in place, so
    /// the occurrences they generated keep their identity; new slots become new entries;
    /// entries without a slot are deleted, except entries this app cannot read, which
    /// are kept as they are. Reconciliation then follows the usual rules
    /// (`OccurrenceReconciler`); occurrences it cannot generate are reported in the
    /// summary's `unresolved`.
    ///
    /// Throws `SchedulingError.invalidDraft` without writing anything if the draft is
    /// not valid.
    @discardableResult
    static func save(
        _ draft: PlanDraft, to plan: TrainingPlan?, today: LocalDate, now: Date,
        in context: ModelContext
    ) throws -> PlanSaveResult {
        let templates = try templates(for: draft, in: context)
        let states = templates.mapValues { template -> PlanDraft.TemplateState in
            (try? template.snapshot()) == nil ? .unreadable : .readable
        }
        let stored = Dictionary(
            (plan?.entries ?? []).compactMap { entry in entry.template.map { (entry.id, $0.id) } },
            uniquingKeysWith: { first, _ in first })
        let issues = draft.validate(templates: states, storedTemplateIDs: stored)
        guard issues.isEmpty else { throw SchedulingError.invalidDraft(issues) }

        return try context.commit {
            let target: TrainingPlan
            if let plan {
                target = plan
            } else {
                target = TrainingPlan(
                    name: "", startDayKey: draft.startDay.dayKey, endDayKey: draft.endDay.dayKey,
                    cycleLengthInWeeks: draft.cycleLengthInWeeks,
                    weekStartRaw: draft.weekStart.rawValue, now: now)
                context.insert(target)
            }
            target.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            target.notes = draft.notes
            target.startDayKey = draft.startDay.dayKey
            target.endDayKey = draft.endDay.dayKey
            target.cycleLengthInWeeks = draft.cycleLengthInWeeks
            target.weekStartRaw = draft.weekStart.rawValue
            target.replaceEntries(with: draft.pattern, templates: templates, in: context)
            let summary = try target.reconcile(today: today, now: now, in: context)
            return PlanSaveResult(plan: target, summary: summary)
        }
    }

    /// Makes the stored entries match `pattern`'s slots. Does not save.
    private func replaceEntries(
        with pattern: PlanPattern, templates: [UUID: WorkoutTemplate], in context: ModelContext
    ) {
        let slotIDs = Set(pattern.slots.map(\.entryID))
        for entry in entries ?? [] where entry.isReadable && !slotIDs.contains(entry.id) {
            context.delete(entry)
            entries?.removeAll { $0.id == entry.id }
        }
        let existing = Dictionary(
            (entries ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for slot in pattern.slots {
            let entry: PlanEntry
            if let current = existing[slot.entryID] {
                entry = current
            } else {
                entry = PlanEntry(
                    id: slot.entryID, kindRaw: slot.kind.rawValue, weekIndex: slot.weekIndex,
                    isoWeekday: slot.weekday.rawValue, orderInDay: slot.orderInDay,
                    minuteOfDay: slot.time?.minuteOfDay)
                context.insert(entry)
                entry.plan = self
            }
            entry.kindRaw = slot.kind.rawValue
            entry.weekIndex = slot.weekIndex
            entry.isoWeekday = slot.weekday.rawValue
            entry.orderInDay = slot.orderInDay
            entry.minuteOfDay = slot.time?.minuteOfDay
            let template = slot.templateID.flatMap { templates[$0] }
            if entry.template?.id != template?.id { entry.template = template }
        }
    }

    /// The templates a draft refers to, by ID. IDs without a template are missing.
    private static func templates(
        for draft: PlanDraft, in context: ModelContext
    ) throws -> [UUID: WorkoutTemplate] {
        let ids = Array(Set(draft.slots.compactMap(\.templateID)))
        guard !ids.isEmpty else { return [:] }
        let found = try context.fetch(
            FetchDescriptor<WorkoutTemplate>(predicate: #Predicate { ids.contains($0.id) }))
        return Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: Ending, archiving, deleting

    /// What ending the plan after `lastDay` would do: which untouched occurrences would
    /// be removed, and which occurrences the user changed would stay
    /// (`keptChangedByUser`). `nil` if the plan is archived or `lastDay` is not allowed
    /// (see `PlanPhase.lastDaysForEnding`).
    func endingPreview(lastDay: LocalDate, today: LocalDate) -> PlanPreview? {
        guard !isArchived, let startDay, let endDay, var pattern,
            PlanPhase.lastDaysForEnding(startDay: startDay, endDay: endDay, today: today)?
                .contains(lastDay) == true
        else { return nil }
        pattern.endDay = lastDay
        return currentPreview(
            desired: pattern.occurrences(from: today), today: today, templates: templatesByID)
    }

    /// Ends a plan in progress early: `lastDay` becomes its last day.
    ///
    /// Untouched occurrences after it are removed. Past occurrences, and future ones the
    /// user moved, customized, skipped, cancelled, or started, stay. A plan that has not
    /// started cannot be ended, because no valid period would remain; archive it. An
    /// archived plan cannot be ended either; restore it first.
    @discardableResult
    func end(
        lastDay: LocalDate, today: LocalDate, now: Date, in context: ModelContext
    ) throws -> ReconciliationSummary {
        guard !isArchived else { throw SchedulingError.planArchived }
        guard let startDay, let endDay else { throw SchedulingError.invalidStoredValue }
        guard
            PlanPhase.lastDaysForEnding(startDay: startDay, endDay: endDay, today: today)?
                .contains(lastDay) == true
        else { throw SchedulingError.invalidLastDay }
        return try changePeriod(from: startDay, to: lastDay, today: today, now: now, in: context)
    }

    /// What archiving the plan would do (see `archive`), or `nil` if it cannot be
    /// archived today.
    func archivingPreview(today: LocalDate) -> PlanPreview? {
        guard !isArchived, phase(today: today)?.allowsArchiving == true else { return nil }
        return currentPreview(desired: [], today: today, templates: templatesByID)
    }

    /// Archives a plan that has not started or has ended: it stops scheduling workouts
    /// from `today` on and moves out of the active plans. Its period stays as it is, so
    /// a plan that has not started keeps a valid period.
    ///
    /// A plan in progress throws `SchedulingError.planInProgress`: end it first, so
    /// its period says when it stopped.
    ///
    /// Untouched future occurrences are removed. Past occurrences and their sessions,
    /// and future occurrences the user changed, stay. `restore` brings the plan back.
    @discardableResult
    func archive(today: LocalDate, now: Date, in context: ModelContext) throws
        -> ReconciliationSummary
    {
        guard !isArchived else { return ReconciliationSummary() }
        guard let phase = phase(today: today) else { throw SchedulingError.invalidStoredValue }
        guard phase.allowsArchiving else { throw SchedulingError.planInProgress }
        return try context.commit {
            isArchived = true
            return try reconcile(today: today, now: now, in: context)
        }
    }

    /// Returns an archived plan to the active plans and schedules its workouts again
    /// from `today` on. Occurrences that still exist are not created a second time.
    @discardableResult
    func restore(today: LocalDate, now: Date, in context: ModelContext) throws
        -> ReconciliationSummary
    {
        guard isArchived else { return ReconciliationSummary() }
        return try context.commit {
            isArchived = false
            return try reconcile(today: today, now: now, in: context)
        }
    }

    /// Deletes the plan permanently, with its entries and all its occurrences, past ones
    /// included: they disappear from the calendar. Recorded sessions are kept; their
    /// link to the occurrence becomes `nil`.
    func delete(in context: ModelContext) throws {
        try context.commit { context.delete(self) }
    }

    // MARK: Every active plan

    /// Reconciles every plan that is not archived and has not ended, each in its own
    /// transaction. Runs at launch and whenever a new day begins.
    ///
    /// Reconciliation is idempotent, so running it often is safe. A plan that fails is
    /// reported and left as it was; the other plans are still reconciled.
    static func reconcileActivePlans(
        today: LocalDate, now: Date, in context: ModelContext
    ) throws -> ActivePlansReconciliation {
        let key = today.dayKey
        let plans = try context.fetch(
            FetchDescriptor<TrainingPlan>(
                predicate: #Predicate { !$0.isArchived && $0.endDayKey >= key },
                sortBy: [SortDescriptor(\.startDayKey)]))
        var result = ActivePlansReconciliation()
        for plan in plans {
            do {
                let summary = try plan.reconcileOccurrences(today: today, now: now, in: context)
                result.reconciledPlanIDs.append(plan.id)
                if !summary.unresolved.isEmpty { result.unresolved[plan.id] = summary.unresolved }
            } catch {
                result.failures.append(.init(planID: plan.id, planName: plan.name, error: error))
            }
        }
        return result
    }
}
