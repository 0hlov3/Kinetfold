import Foundation
import SwiftData

/// The result of applying a template's changes to its scheduled occurrences.
nonisolated struct TemplatePropagation: Hashable, Sendable {
    /// Occurrences whose snapshot was replaced.
    var updated: [UUID] = []
    /// Eligible occurrences whose stored snapshot could not be read. They are left
    /// untouched instead of being overwritten.
    var unreadable: [UUID] = []
}

/// Which future scheduled workouts an update of a template reaches, counted before the
/// user decides, so the choice can say what it affects.
nonisolated struct TemplateUpdateImpact: Hashable, Sendable {
    /// Would get the new version.
    var updated = 0
    /// Changed for their day by the user, or replaced: they keep their own copy.
    var keptCustomized = 0
    /// Started or recorded: they keep the version they were done with.
    var keptStarted = 0
    /// Skipped: they keep their copy, so undoing the skip brings back what was planned.
    var keptSkipped = 0
    /// Their stored copy cannot be read, so it is not overwritten.
    var unreadable = 0

    var kept: Int { keptCustomized + keptStarted + keptSkipped + unreadable }
}

/// What `WorkoutTemplate.remove` did.
nonisolated enum TemplateRemoval: Hashable, Sendable {
    /// Still referenced by an active plan or a future occurrence: hidden from the
    /// library, but kept so those keep working.
    case archived
    case deleted
}

extension WorkoutTemplate {
    var activity: ActivityKind? { ActivityKind(rawValue: activityRaw) }

    /// The template's content. Throws instead of guessing if it cannot be read; the
    /// stored bytes stay as they are.
    func content() throws(PayloadError) -> WorkoutContent {
        try PayloadCoding.decode(WorkoutContent.self, from: contentData)
    }

    /// The complete workout definition, as copied into scheduled workouts and sessions.
    func snapshot() throws(PayloadError) -> WorkoutSnapshot {
        guard let activity else { throw .corrupt("Unknown activity '\(activityRaw)'") }
        return WorkoutSnapshot(
            title: name, activity: activity, customActivityName: customActivityName,
            notes: notes, content: try content())
    }

    // MARK: Creating and editing

    /// Validates `definition` and saves it as a new template.
    @discardableResult
    static func create(
        _ definition: WorkoutSnapshot, now: Date, in context: ModelContext
    ) throws -> WorkoutTemplate {
        let valid = try definition.validated()
        let data = try PayloadCoding.encode(valid.content)
        return try context.commit {
            let template = WorkoutTemplate(
                name: valid.title, activityRaw: valid.activity.rawValue,
                customActivityName: valid.customActivityName, notes: valid.notes,
                contentData: data, now: now)
            context.insert(template)
            return template
        }
    }

    /// Replaces the template's definition ("update template only").
    ///
    /// Scheduled workouts keep their snapshots and sessions keep theirs; nothing else
    /// changes. Use `updateAndApplyToFutureOccurrences` to also update the schedule.
    ///
    /// A definition equal to the stored one changes nothing: the content revision and
    /// `updatedAt` stay as they are, so saving an editor without changes does not make
    /// scheduled workouts look outdated.
    func update(to definition: WorkoutSnapshot, now: Date, in context: ModelContext) throws {
        let data = try PayloadCoding.encode(try definition.validated().content)
        if (try? snapshot()) == definition { return }
        try context.commit { replaceDefinition(definition, contentData: data, now: now) }
    }

    /// Saves a copy of this template as a new template named `title`.
    ///
    /// Steps, repeat blocks, and exercises get new IDs, so the copy shares no element
    /// identity with the original; `exerciseDefinitionID` is kept, because the exercises
    /// are the same. Throws, creating nothing, if the content cannot be read.
    @discardableResult
    func duplicate(title: String, now: Date, in context: ModelContext) throws -> WorkoutTemplate {
        var copy = try snapshot()
        copy.title = title
        copy.content = copy.content.withFreshIdentifiers()
        return try Self.create(copy, now: now, in: context)
    }

    /// Replaces the definition and applies it to eligible future occurrences, in one
    /// transaction ("update template and future scheduled workouts").
    @discardableResult
    func updateAndApplyToFutureOccurrences(
        _ definition: WorkoutSnapshot, today: LocalDate, now: Date, in context: ModelContext
    ) throws -> TemplatePropagation {
        let data = try PayloadCoding.encode(try definition.validated().content)
        return try context.commit {
            replaceDefinition(definition, contentData: data, now: now)
            return try propagate(from: today, now: now)
        }
    }

    /// Copies the current definition into eligible future occurrences.
    @discardableResult
    func applyToFutureOccurrences(
        from today: LocalDate, now: Date, in context: ModelContext
    ) throws -> TemplatePropagation {
        try context.commit { try propagate(from: today, now: now) }
    }

    /// The occurrences that `applyToFutureOccurrences` would update: workouts scheduled
    /// from this template on or after `today` that are still planned, were never
    /// customized or started, and are older than the template's current revision.
    ///
    /// Past occurrences are never updated: they are the plan's history.
    func eligibleOccurrences(from today: LocalDate) -> [ScheduledWorkout] {
        (scheduledWorkouts ?? []).filter { occurrence in
            guard let day = occurrence.day else { return false }
            return day >= today && occurrence.kind == .workout
                && occurrence.planningStatus == .planned && !occurrence.isCustomized
                && (occurrence.sessions ?? []).isEmpty
                && occurrence.sourceTemplateRevision != contentRevision
        }
    }

    /// How applying the template to its future scheduled workouts would treat each of
    /// them: the same rules as `applyToFutureOccurrences`, without changing anything.
    ///
    /// - Parameter afterEditing: count as if the template's content were about to
    ///   change, so every eligible occurrence would be out of date. Otherwise only
    ///   occurrences older than the current revision count as updated.
    ///
    /// Cancelled occurrences and occurrences before `today` are not counted: they are
    /// not on the schedule, or are history.
    func updateImpact(from today: LocalDate, afterEditing: Bool) -> TemplateUpdateImpact {
        var impact = TemplateUpdateImpact()
        for occurrence in scheduledWorkouts ?? [] {
            guard let day = occurrence.day, day >= today, occurrence.kind == .workout,
                let status = occurrence.planningStatus, status != .cancelled
            else { continue }
            if !(occurrence.sessions ?? []).isEmpty {
                impact.keptStarted += 1
            } else if status == .skipped {
                impact.keptSkipped += 1
            } else if occurrence.isCustomized {
                impact.keptCustomized += 1
            } else if afterEditing || occurrence.sourceTemplateRevision != contentRevision {
                if (try? occurrence.snapshot()) == nil {
                    impact.unreadable += 1
                } else {
                    impact.updated += 1
                }
            }
        }
        return impact
    }

    // MARK: Removing

    /// Removes the template from the library.
    ///
    /// If an active plan (not archived, not yet ended) or a future planned occurrence
    /// still uses it, the template is archived instead of deleted, so those keep working.
    /// Otherwise it is deleted. Either way, scheduled workouts and sessions keep their
    /// own snapshots and the template's ID, so nothing scheduled or recorded is lost.
    @discardableResult
    func remove(today: LocalDate, now: Date, in context: ModelContext) throws -> TemplateRemoval {
        let usedByActivePlan = (planEntries ?? []).contains { entry in
            guard let plan = entry.plan, !plan.isArchived else { return false }
            return plan.endDayKey >= today.dayKey
        }
        let usedByFutureOccurrence = (scheduledWorkouts ?? []).contains { occurrence in
            occurrence.planningStatus == .planned && occurrence.dayKey >= today.dayKey
        }
        return try context.commit {
            if usedByActivePlan || usedByFutureOccurrence {
                isArchived = true
                updatedAt = now
                return .archived
            }
            context.delete(self)
            return .deleted
        }
    }

    /// Hides the template from the active library. Plans and scheduled workouts that use
    /// it keep working. Does nothing if it is already archived.
    func archive(now: Date, in context: ModelContext) throws {
        guard !isArchived else { return }
        try context.commit {
            isArchived = true
            updatedAt = now
        }
    }

    /// Returns an archived template to the active library. Does nothing if it is not
    /// archived.
    func restore(now: Date, in context: ModelContext) throws {
        guard isArchived else { return }
        try context.commit {
            isArchived = false
            updatedAt = now
        }
    }

    var librarySortKey: LibrarySortKey {
        LibrarySortKey(name: name, createdAt: createdAt, id: id)
    }

    // MARK: Helpers

    private func replaceDefinition(_ definition: WorkoutSnapshot, contentData: Data, now: Date) {
        name = definition.title
        activityRaw = definition.activity.rawValue
        customActivityName = definition.customActivityName
        notes = definition.notes
        self.contentData = contentData
        contentRevision += 1
        updatedAt = now
    }

    private func propagate(from today: LocalDate, now: Date) throws -> TemplatePropagation {
        let data = try PayloadCoding.encode(try snapshot())
        var result = TemplatePropagation()
        for occurrence in eligibleOccurrences(from: today) {
            // An occurrence whose snapshot cannot be read might hold something a newer
            // app version wrote; do not overwrite it.
            guard (try? occurrence.snapshot()) != nil else {
                result.unreadable.append(occurrence.id)
                continue
            }
            occurrence.snapshotData = data
            occurrence.sourceTemplateRevision = contentRevision
            occurrence.updatedAt = now
            result.updated.append(occurrence.id)
        }
        return result
    }
}
