import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// Saving plan drafts, previews, the plan lifecycle, and reconciling every active plan,
/// against a real (in-memory or on-disk) store.
@MainActor
struct PlanPersistenceTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let today = TestClock.today  // Monday, 21 December 2026

    private let run: WorkoutTemplate
    private let lift: WorkoutTemplate

    init() throws {
        store = try TestStore()
        run = try WorkoutTemplate.create(Fixture.intervals, now: TestClock.now, in: store.context)
        lift = try WorkoutTemplate.create(Fixture.strength, now: TestClock.now, in: store.context)
    }

    // MARK: Helpers

    private func time(_ hour: Int) -> LocalTime { LocalTime(hour: hour, minute: 0)! }

    /// Four weeks, Monday 21 December 2026 to Sunday 17 January 2027.
    private func weeklyDraft(_ slots: [PlanDraft.Slot]) -> PlanDraft {
        PlanDraft(
            name: "Base", startDay: today, endDay: Fixture.date(2027, 1, 17), weekStart: .monday,
            slots: slots)
    }

    /// By day, then in the order of the day.
    private func inScheduleOrder(_ occurrences: [ScheduledWorkout]) -> [ScheduledWorkout] {
        occurrences.sorted {
            ($0.dayKey, $0.dayOrderKey) < ($1.dayKey, $1.dayOrderKey)
        }
    }

    private func occurrences(of plan: TrainingPlan) -> [ScheduledWorkout] {
        inScheduleOrder(plan.scheduledWorkouts ?? [])
    }

    private func occurrences(on day: LocalDate) throws -> [ScheduledWorkout] {
        let key = day.dayKey
        return inScheduleOrder(
            try context.fetch(
                FetchDescriptor<ScheduledWorkout>(predicate: #Predicate { $0.dayKey == key })))
    }

    private func title(_ occurrence: ScheduledWorkout) -> String? {
        try? occurrence.snapshot().title
    }

    // MARK: Saving drafts

    @Test func savingAWeeklyPlanCreatesEverythingInOneSave() throws {
        let draft = weeklyDraft([
            .workout(run.id, on: .tuesday, at: time(7)),
            .workout(lift.id, on: .thursday),
            .rest(on: .sunday),
        ])
        let result = try TrainingPlan.save(draft, to: nil, today: today, now: now, in: context)

        #expect(!context.hasChanges)
        #expect(result.summary.created == 12)
        #expect(result.summary.unresolved.isEmpty)
        let plan = result.plan
        #expect(plan.name == "Base")
        #expect(plan.entries?.count == 3)
        let all = occurrences(of: plan)
        #expect(all.count { $0.kind == .rest } == 4)
        #expect(all.filter { $0.kind == .workout }.allSatisfy { $0.snapshotData != nil })
        #expect(try occurrences(on: Fixture.date(2026, 12, 22)).first?.time == time(7))
        #expect(PlanDraft(plan) == draft)
    }

    @Test func multiWeekCycle() throws {
        var draft = weeklyDraft([
            .workout(run.id, weekIndex: 0, on: .monday),
            .workout(lift.id, weekIndex: 1, on: .monday),
        ])
        draft.cycleLengthInWeeks = 2
        let plan = try TrainingPlan.save(draft, to: nil, today: today, now: now, in: context).plan
        let mondays = occurrences(of: plan).map { (title($0), $0.dayKey) }
        #expect(mondays.map(\.0) == ["Intervals", "Upper Body", "Intervals", "Upper Body"])
        #expect(mondays.map(\.1) == [20_261_221, 20_261_228, 20_270_104, 20_270_111])
    }

    /// The user's order wins over times, when saving and after reconciling.
    @Test func severalWorkoutsOnADayKeepTheUsersOrder() throws {
        let evening = PlanDraft.Slot.workout(lift.id, on: .monday, at: time(18))
        let morning = PlanDraft.Slot.workout(run.id, on: .monday, at: time(7))
        let plan = try TrainingPlan.save(
            weeklyDraft([evening, morning]), to: nil, today: today, now: now, in: context
        ).plan

        #expect(try occurrences(on: today).map(title) == ["Upper Body", "Intervals"])
        _ = try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
        #expect(try occurrences(on: today).map(title) == ["Upper Body", "Intervals"])
        // Saving it again unchanged changes nothing.
        let again = try TrainingPlan.save(
            try #require(PlanDraft(plan)), to: plan, today: today, now: now, in: context)
        #expect(again.summary == ReconciliationSummary())
        #expect(try occurrences(on: today).map(title) == ["Upper Body", "Intervals"])
    }

    /// A position the user gave an occurrence by hand survives reconciliation of every
    /// plan, as does a workout scheduled by hand on the same day.
    @Test func manualOrderSurvivesReconciliation() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday), .workout(lift.id, on: .monday)]),
            to: nil, today: today, now: now, in: context
        ).plan
        let added = try ScheduledWorkout.schedule(
            run, on: today, plan: nil, now: now, in: context)
        // The user moved the second workout to the top of the day (as reordering will).
        let moved = try #require(try occurrences(on: today).last { $0.plan != nil })
        try context.commit {
            moved.orderInDay = -1
            moved.isRescheduled = true
        }
        let expected = try occurrences(on: today).map(\.id)
        #expect(expected.first == moved.id)
        #expect(expected.last == added.id)

        _ = try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
        _ = try plan.reconcileOccurrences(today: today, now: now, in: context)
        #expect(try occurrences(on: today).map(\.id) == expected)
    }

    @Test func editingASlotUpdatesItsUntouchedOccurrencesInPlace() throws {
        let slot = PlanDraft.Slot.workout(run.id, on: .tuesday)
        let plan = try TrainingPlan.save(
            weeklyDraft([slot]), to: nil, today: today, now: now, in: context
        ).plan
        let before = occurrences(of: plan)
        try before[1].skip(now: now, in: context)

        var draft = try #require(PlanDraft(plan))
        draft.slots[0].time = time(6)
        draft.slots[0].templateID = lift.id
        let result = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)

        #expect(result.summary.updated == 3)
        let after = occurrences(of: plan)
        #expect(after.map(\.id) == before.map(\.id))
        #expect(after.filter { $0.planningStatus == .planned }.allSatisfy { $0.time == time(6) })
        #expect(
            after.filter { $0.planningStatus == .planned }.allSatisfy { title($0) == "Upper Body" })
        // The skipped one is the user's: unchanged.
        #expect(after[1].time == nil)
        #expect(title(after[1]) == "Intervals")
    }

    @Test func movingASlotToAnotherDayMovesOnlyUntouchedOccurrences() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .tuesday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        let customized = occurrences(of: plan)[0]
        var snapshot = try customized.snapshot()
        snapshot.notes = "Mine"
        try customized.customize(snapshot, now: now, in: context)

        var draft = try #require(PlanDraft(plan))
        draft.slots[0].weekday = .wednesday
        let result = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)

        #expect(result.summary.removed == 3)
        #expect(result.summary.created == 4)
        let days = occurrences(of: plan).map { $0.day!.weekday }
        #expect(days == [.tuesday, .wednesday, .wednesday, .wednesday, .wednesday])
        #expect(try customized.snapshot().notes == "Mine")
    }

    @Test func invalidDraftsWriteNothing() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        let before = occurrences(of: plan).map(\.id)

        var draft = try #require(PlanDraft(plan))
        draft.name = ""
        draft.append(.workout(Fixture.id(999), on: .friday))
        #expect(throws: SchedulingError.self) {
            try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)
        }
        #expect(plan.name == "Base")
        #expect(plan.entries?.count == 1)
        #expect(occurrences(of: plan).map(\.id) == before)
        #expect(!context.hasChanges)
    }

    /// Editing a draft and dropping it, as Cancel does, leaves the store as it was.
    @Test func cancellingADraftChangesNothing() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        var draft = try #require(PlanDraft(plan))
        draft.name = "Changed"
        draft.slots.removeAll()
        draft.cycleLengthInWeeks = 3
        _ = try TrainingPlan.preview(draft, of: plan, today: today, in: context)

        #expect(!context.hasChanges)
        #expect(plan.name == "Base")
        #expect(plan.entries?.count == 1)
        #expect(occurrences(of: plan).count == 4)
    }

    // MARK: Previews

    @Test func previewMatchesTheSaveForNewAndEditedPlans() throws {
        let draft = weeklyDraft([.workout(run.id, on: .monday), .rest(on: .wednesday)])
        let newPreview = try TrainingPlan.preview(draft, of: nil, today: today, in: context)
        let created = try TrainingPlan.save(draft, to: nil, today: today, now: now, in: context)
        #expect(newPreview.summary == created.summary)
        #expect(newPreview.desired.count == occurrences(of: created.plan).count)

        let plan = created.plan
        try occurrences(of: plan)[2].reschedule(
            to: Fixture.date(2027, 1, 5), at: nil, now: now, in: context)
        var edited = try #require(PlanDraft(plan))
        edited.slots.removeAll { $0.kind == .rest }
        edited.slots[0].time = time(9)
        edited.append(.workout(lift.id, on: .friday))
        let editPreview = try TrainingPlan.preview(edited, of: plan, today: today, in: context)
        let saved = try TrainingPlan.save(edited, to: plan, today: today, now: now, in: context)

        #expect(editPreview.summary == saved.summary)
        #expect(editPreview.keptChangedByUser.count == 1)
        // Reconciling again afterwards changes nothing.
        #expect(
            try plan.reconcileOccurrences(today: today, now: now, in: context)
                == ReconciliationSummary())
    }

    /// Saving recomputes against the store as it is then, not as the preview saw it.
    @Test func savingUsesTheCurrentStoreNotAStalePreview() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        var draft = try #require(PlanDraft(plan))
        draft.slots.removeAll()
        let preview = try TrainingPlan.preview(draft, of: plan, today: today, in: context)
        #expect(preview.summary.removed == 4)

        // Meanwhile, the user skips one of them.
        try occurrences(of: plan)[3].skip(now: now, in: context)
        let saved = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)

        #expect(saved.summary.removed == 3)
        #expect(occurrences(of: plan).map(\.planningStatus) == [.skipped])
    }

    // MARK: Unreadable templates

    private func makeUnreadable(_ template: WorkoutTemplate) throws {
        try context.commit {
            template.contentData = Data(#"{"formatVersion":99,"payload":{}}"#.utf8)
        }
    }

    @Test func unreadableTemplatesCannotBeChosenForNewSlots() throws {
        try makeUnreadable(lift)
        let slot = PlanDraft.Slot.workout(lift.id, on: .monday)
        #expect(throws: SchedulingError.invalidDraft([.unreadableTemplate(slot: slot.id)])) {
            try TrainingPlan.save(weeklyDraft([slot]), to: nil, today: today, now: now, in: context)
        }
        #expect(try store.fetchAll(TrainingPlan.self).isEmpty)
    }

    /// When a plan's template becomes unreadable, the occurrences that already have a
    /// valid snapshot stay as they are; the ones that cannot be generated are reported,
    /// every time, until the template can be read again.
    @Test func unreadableTemplateKeepsExistingSnapshotsAndReportsMissingOnes() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(lift.id, on: .monday), .workout(run.id, on: .tuesday)]),
            to: nil, today: today, now: now, in: context
        ).plan
        let existing = occurrences(of: plan).map(\.id)
        let snapshots = occurrences(of: plan).map(\.snapshotData)
        try makeUnreadable(lift)

        // The plan still opens as a draft and can be changed: four more weeks.
        var draft = try #require(PlanDraft(plan))
        draft.endDay = Fixture.date(2027, 2, 14)
        let preview = try TrainingPlan.preview(draft, of: plan, today: today, in: context)
        let saved = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)

        #expect(saved.summary == preview.summary)
        #expect(saved.summary.created == 4)  // the Tuesdays
        #expect(saved.summary.unresolved.count == 4)  // the Mondays
        #expect(saved.summary.unresolved.allSatisfy { $0.reason == .unreadableTemplate(lift.id) })
        let all = occurrences(of: plan)
        #expect(Array(all.map(\.id).filter(existing.contains)) == existing)
        #expect(existing.map { id in all.first { $0.id == id }?.snapshotData } == snapshots)

        // Reported again, never created or duplicated.
        let again = try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
        #expect(again.unresolved[plan.id]?.count == 4)
        #expect(again.failures.isEmpty)
        #expect(occurrences(of: plan).count == all.count)

        // Once the template can be read again, the missing workouts are generated.
        try lift.update(to: Fixture.strength, now: now, in: context)
        let repaired = try plan.reconcileOccurrences(today: today, now: now, in: context)
        #expect(repaired.created == 4)
        #expect(repaired.unresolved.isEmpty)
    }

    // MARK: Ending, archiving, deleting

    @Test func endingKeepsHistoryAndOccurrencesTheUserChanged() throws {
        let started = Fixture.date(2026, 12, 7)
        var draft = weeklyDraft([.workout(run.id, on: .monday), .workout(lift.id, on: .thursday)])
        draft.startDay = started
        let plan = try TrainingPlan.save(
            draft, to: nil, today: started, now: now, in: context
        ).plan
        let future = occurrences(of: plan).filter { $0.dayKey > today.dayKey }
        try future[1].skip(now: now, in: context)
        try future[2].reschedule(to: Fixture.date(2027, 1, 2), at: nil, now: now, in: context)

        let lastDay = Fixture.date(2026, 12, 21)
        let preview = try #require(plan.endingPreview(lastDay: lastDay, today: today))
        let summary = try plan.end(lastDay: lastDay, today: today, now: now, in: context)

        #expect(summary == preview.summary)
        #expect(Set(preview.keptChangedByUser) == [future[1].id, future[2].id])
        #expect(plan.endDay == lastDay)
        let remaining = occurrences(of: plan)
        #expect(remaining.filter { $0.dayKey < today.dayKey }.count == 4)
        #expect(
            Set(remaining.filter { $0.dayKey > lastDay.dayKey }.map(\.id))
                == [future[1].id, future[2].id])
    }

    @Test func aPlanThatHasNotStartedCannotBeEndedButCanBeArchived() throws {
        var draft = weeklyDraft([.workout(run.id, on: .monday)])
        draft.startDay = Fixture.date(2026, 12, 28)
        let plan = try TrainingPlan.save(draft, to: nil, today: today, now: now, in: context).plan
        let first = occurrences(of: plan)[0]
        try first.skip(now: now, in: context)

        #expect(plan.endingPreview(lastDay: today, today: today) == nil)
        #expect(throws: SchedulingError.invalidLastDay) {
            try plan.end(lastDay: today, today: today, now: now, in: context)
        }
        #expect(plan.endDayKey == 20_270_117)
        #expect(!context.hasChanges)

        let preview = try #require(plan.archivingPreview(today: today))
        let summary = try plan.archive(today: today, now: now, in: context)
        #expect(summary == preview.summary)
        #expect(summary.removed == 2)
        #expect(preview.keptChangedByUser == [first.id])
        #expect(plan.isArchived)
        // The period is unchanged and still valid.
        #expect(plan.startDayKey == 20_261_228)
        #expect(plan.endDayKey == 20_270_117)
        #expect(occurrences(of: plan).map(\.id) == [first.id])
        // Archived plans are left alone by daily reconciliation.
        #expect(
            try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
                .reconciledPlanIDs.isEmpty)

        let restored = try plan.restore(today: today, now: now, in: context)
        #expect(restored.created == 2)
        #expect(occurrences(of: plan).count == 3)
        #expect(occurrences(of: plan)[0].id == first.id)
    }

    @Test func archivingKeepsHistory() throws {
        var draft = weeklyDraft([.workout(run.id, on: .monday)])
        draft.startDay = Fixture.date(2026, 12, 7)
        let plan = try TrainingPlan.save(
            draft, to: nil, today: Fixture.date(2026, 12, 7), now: now, in: context
        ).plan
        let past = occurrences(of: plan)[0]
        let session = try WorkoutSession.start(past, at: now, in: Fixture.berlin, context: context)
        guard case .started(let attempt) = session else {
            Issue.record("Expected a new session")
            return
        }
        try attempt.finish(at: now, in: context)

        // A plan in progress is ended first; today's untouched workout goes with it.
        try plan.end(lastDay: Fixture.date(2026, 12, 20), today: today, now: now, in: context)
        try plan.archive(today: today, now: now, in: context)
        #expect(occurrences(of: plan).count == 2)  // 7 and 14 December
        #expect(past.calendarStatus(today: today) == .completed)
        #expect(occurrences(of: plan)[1].calendarStatus(today: today) == .missed)
    }

    /// The lifecycle rules hold in the domain operations themselves, not only in the
    /// controls a screen offers.
    @Test func aPlanInProgressIsEndedBeforeItIsArchived() throws {
        var draft = weeklyDraft([.workout(run.id, on: .monday)])
        draft.startDay = Fixture.date(2026, 12, 7)
        let plan = try TrainingPlan.save(
            draft, to: nil, today: Fixture.date(2026, 12, 7), now: now, in: context
        ).plan
        let before = occurrences(of: plan).map(\.id)

        #expect(plan.archivingPreview(today: today) == nil)
        #expect(throws: SchedulingError.planInProgress) {
            try plan.archive(today: today, now: now, in: context)
        }
        #expect(!plan.isArchived)
        #expect(!context.hasChanges)
        #expect(occurrences(of: plan).map(\.id) == before)

        try plan.end(lastDay: Fixture.date(2026, 12, 20), today: today, now: now, in: context)
        #expect(plan.archivingPreview(today: today) != nil)
        try plan.archive(today: today, now: now, in: context)
        #expect(plan.isArchived)

        // An archived plan cannot be ended; it is restored first.
        let earlier = Fixture.date(2026, 12, 14)
        #expect(plan.endingPreview(lastDay: earlier, today: earlier) == nil)
        #expect(throws: SchedulingError.planArchived) {
            try plan.end(lastDay: earlier, today: earlier, now: now, in: context)
        }
        #expect(plan.endDayKey == 20_261_220)
        #expect(!context.hasChanges)
    }

    /// Archiving and restoring an upcoming plan, also after it would have started:
    /// every occurrence the user changed stays exactly as it was, nothing is created
    /// twice, and days already past are not filled in.
    @Test func archivingAndRestoringKeepsChangedOccurrencesAndCreatesNoDuplicates() throws {
        var draft = weeklyDraft([
            .workout(run.id, on: .monday), .workout(lift.id, on: .thursday),
        ])
        draft.startDay = Fixture.date(2026, 12, 28)
        let plan = try TrainingPlan.save(draft, to: nil, today: today, now: now, in: context).plan
        let all = occurrences(of: plan)  // 28 and 31 Dec, 4, 7, 11, 14 Jan
        #expect(all.count == 6)
        try all[0].skip(now: now, in: context)
        try all[1].reschedule(to: Fixture.date(2027, 1, 2), at: time(9), now: now, in: context)
        try all[2].customize(Fixture.strength, now: now, in: context)
        try all[4].cancel(now: now, in: context)
        let changed = [all[0], all[1], all[2], all[4]]
        struct State: Equatable {
            let dayKey: Int, minuteOfDay: Int?, statusRaw: String, snapshotData: Data?
        }
        func state(_ o: ScheduledWorkout) -> State {
            State(
                dayKey: o.dayKey, minuteOfDay: o.minuteOfDay, statusRaw: o.statusRaw,
                snapshotData: o.snapshotData)
        }
        let changedStates = changed.map(state)

        let archived = try plan.archive(today: today, now: now, in: context)
        #expect(archived.removed == 2)  // 7 and 14 January
        #expect(Set(occurrences(of: plan).map(\.id)) == Set(changed.map(\.id)))

        // Restored on 4 January: the plan is now in progress.
        let later = Fixture.date(2027, 1, 4)
        let restored = try plan.restore(today: later, now: now, in: context)
        #expect(restored.created == 2)  // 7 and 14 January again
        #expect(restored.updated == 0)
        #expect(restored.removed == 0)
        let again = try TrainingPlan.reconcileActivePlans(today: later, now: now, in: context)
        #expect(again.reconciledPlanIDs == [plan.id])
        #expect(try plan.reconcileOccurrences(today: later, now: now, in: context) == .init())

        let after = occurrences(of: plan)
        #expect(after.count == 6)
        let keys = after.map { "\($0.sourceEntryID!)-\($0.originalDayKey)" }
        #expect(Set(keys).count == keys.count)
        #expect(changed.map(state) == changedStates)
        #expect(Set(after.map(\.id)).isSuperset(of: changed.map(\.id)))
    }

    /// Once an unreadable template can be read again, reconciliation creates the
    /// occurrences that are missing from today on, and nothing else: existing
    /// snapshots, changed occurrences, and days already past stay as they are.
    @Test func aRepairedTemplateGeneratesOnlyMissingEligibleOccurrences() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(lift.id, on: .monday), .workout(run.id, on: .tuesday)]),
            to: nil, today: today, now: now, in: context
        ).plan
        try makeUnreadable(lift)
        var draft = try #require(PlanDraft(plan))
        draft.endDay = Fixture.date(2027, 2, 14)
        let saved = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)
        #expect(saved.summary.unresolved.count == 4)  // 18 and 25 Jan, 1 and 8 Feb

        let cancelled = try #require(try occurrences(on: Fixture.date(2027, 1, 12)).first)
        try cancelled.cancel(now: now, in: context)
        let before = occurrences(of: plan)
        let snapshots = before.map(\.snapshotData)

        // Repaired on 25 January: the missing Monday on 18 January is already past.
        try lift.update(to: Fixture.strength, now: now, in: context)
        let later = Fixture.date(2027, 1, 25)
        let repaired = try TrainingPlan.reconcileActivePlans(today: later, now: now, in: context)
        #expect(repaired.failures.isEmpty)
        #expect(repaired.unresolved.isEmpty)

        let after = occurrences(of: plan)
        let new = after.filter { !before.map(\.id).contains($0.id) }
        #expect(new.map(\.dayKey) == [20_270_125, 20_270_201, 20_270_208])
        #expect(new.allSatisfy { $0.template?.id == lift.id && $0.snapshotData != nil })
        #expect(before.map { id in after.first { $0.id == id.id }?.snapshotData } == snapshots)
        #expect(cancelled.planningStatus == .cancelled)
        #expect(try occurrences(on: Fixture.date(2027, 1, 18)).count == 0)
        let keys = after.map { "\($0.sourceEntryID!)-\($0.originalDayKey)" }
        #expect(Set(keys).count == keys.count)

        // Running it again changes nothing.
        #expect(try plan.reconcileOccurrences(today: later, now: now, in: context) == .init())
    }

    @Test func deletingAPlanKeepsSessions() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        let first = occurrences(of: plan)[0]
        guard
            case .started(let session) = try WorkoutSession.start(
                first, at: now, in: Fixture.berlin, context: context)
        else {
            Issue.record("Expected a new session")
            return
        }
        try session.finish(at: now, in: context)

        try plan.delete(in: context)
        #expect(try store.fetchAll(TrainingPlan.self).isEmpty)
        #expect(try store.fetchAll(PlanEntry.self).isEmpty)
        #expect(try store.fetchAll(ScheduledWorkout.self).isEmpty)
        #expect(try store.fetchAll(WorkoutSession.self).map(\.id) == [session.id])
        #expect(session.scheduledWorkout == nil)
        #expect(try session.snapshot() == Fixture.intervals)
    }

    // MARK: Every active plan

    @Test func reconcilesEveryActivePlanAndReportsFailuresSeparately() throws {
        let first = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        var second = weeklyDraft([.workout(lift.id, on: .monday)])
        second.name = "Strength"
        let other = try TrainingPlan.save(second, to: nil, today: today, now: now, in: context).plan
        var ended = weeklyDraft([])
        ended.startDay = Fixture.date(2026, 11, 2)
        ended.endDay = Fixture.date(2026, 11, 29)
        try TrainingPlan.save(ended, to: nil, today: today, now: now, in: context)

        // Two plans on the same Mondays: both workouts are there, in a stable order.
        #expect(try occurrences(on: today).count == 2)

        let result = try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
        #expect(Set(result.reconciledPlanIDs) == [first.id, other.id])
        #expect(result.failures.isEmpty)

        // One plan's stored values become unreadable: it is reported, the other is not
        // affected, and its stored workouts stay readable.
        let otherOccurrences = occurrences(of: other).map(\.id)
        try context.commit { other.weekStartRaw = 0 }
        let monday = Fixture.date(2026, 12, 28)
        let later = try TrainingPlan.reconcileActivePlans(today: monday, now: now, in: context)
        #expect(later.reconciledPlanIDs == [first.id])
        #expect(later.failures.map(\.planID) == [other.id])
        #expect(!context.hasChanges)
        #expect(occurrences(of: other).map(\.id) == otherOccurrences)
        #expect(try occurrences(on: monday).count == 2)
        #expect(try occurrences(on: monday).allSatisfy { title($0) != nil })

        // The failure is recoverable: once the value is valid again, trying again works.
        try context.commit { other.weekStartRaw = ISOWeekday.monday.rawValue }
        let retried = try TrainingPlan.reconcileActivePlans(today: monday, now: now, in: context)
        #expect(retried.failures.isEmpty)
        #expect(Set(retried.reconciledPlanIDs) == [first.id, other.id])
        #expect(occurrences(of: other).map(\.id) == otherOccurrences)
    }

    /// The app was not opened for several days: reopening the store and reconciling
    /// for the new day keeps the days in between as history (missed), and creates and
    /// removes nothing.
    @Test func relaunchAfterSeveralDays() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            var occurrenceCount = 0
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let context = container.mainContext
                let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
                let plan = try TrainingPlan.save(
                    weeklyDraft([
                        .workout(template.id, on: .monday), .workout(template.id, on: .wednesday),
                    ]),
                    to: nil, today: today, now: now, in: context
                ).plan
                occurrenceCount = plan.scheduledWorkouts?.count ?? 0
            }

            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let context = container.mainContext
            let later = Fixture.date(2026, 12, 26)
            let result = try TrainingPlan.reconcileActivePlans(
                today: later, now: now.addingTimeInterval(5 * 86_400), in: context)
            #expect(result.failures.isEmpty)
            let stored = try context.fetch(FetchDescriptor<ScheduledWorkout>())
            #expect(stored.count == occurrenceCount)
            let statuses = stored.filter { $0.dayKey < later.dayKey }
                .compactMap { $0.calendarStatus(today: later) }
            #expect(statuses == [.missed, .missed])
        }
    }
}
