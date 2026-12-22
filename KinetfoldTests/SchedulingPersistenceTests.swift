import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// Plans, occurrences, and the snapshot rules, against a real (in-memory) store.
@MainActor
struct SchedulingPersistenceTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let today = TestClock.today  // Monday, 21 December 2026

    init() throws { store = try TestStore() }

    private func occurrences(on day: LocalDate) throws -> [ScheduledWorkout] {
        let key = day.dayKey
        return try context.fetch(
            FetchDescriptor<ScheduledWorkout>(
                predicate: #Predicate { $0.dayKey == key }, sortBy: [SortDescriptor(\.orderInDay)]))
    }

    private func makePlan(
        to end: LocalDate = Fixture.date(2027, 1, 17)
    ) throws -> (TrainingPlan, WorkoutTemplate) {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Base", from: today, to: end, now: now, in: context)
        try plan.addWorkout(template, on: .tuesday, today: today, now: now, in: context)
        return (plan, template)
    }

    private func sorted(_ plan: TrainingPlan) -> [ScheduledWorkout] {
        (plan.scheduledWorkouts ?? []).sorted {
            ($0.dayKey, $0.orderInDay) < ($1.dayKey, $1.orderInDay)
        }
    }

    // MARK: Plans

    @Test func createAndRetrievePlans() throws {
        let (plan, template) = try makePlan()
        try TrainingPlan.create(
            name: "Strength", from: today, to: Fixture.date(2027, 3, 31), cycleLengthInWeeks: 2,
            weekStart: .sunday, now: now, in: context)

        let plans = try context.fetch(
            FetchDescriptor<TrainingPlan>(sortBy: [SortDescriptor(\.name)]))
        #expect(plans.map(\.name) == ["Base", "Strength"])
        #expect(plans[1].cycleLengthInWeeks == 2)
        #expect(plans[1].weekStart == .sunday)
        #expect(plans[0].startDay == today)
        #expect(
            sorted(plan).map(\.day) == [
                Fixture.date(2026, 12, 22), Fixture.date(2026, 12, 29), Fixture.date(2027, 1, 5),
                Fixture.date(2027, 1, 12),
            ])
        #expect(
            sorted(plan).allSatisfy { $0.template === template && $0.planningStatus == .planned })
    }

    @Test func invalidPlansAreRejected() throws {
        #expect(throws: SchedulingError.invalidPlan([.init(.invertedRange)])) {
            try TrainingPlan.create(
                name: "x", from: today, to: Fixture.date(2026, 12, 1), now: now, in: context)
        }
        #expect(throws: SchedulingError.invalidPlan([.init(.valueTooLarge)])) {
            try TrainingPlan.create(
                name: "x", from: today, to: Fixture.date(2029, 1, 1), now: now, in: context)
        }
        #expect(try store.fetchAll(TrainingPlan.self).isEmpty)
    }

    @Test func severalWorkoutsOnTheSameDayKeepTheirOrder() throws {
        let (plan, _) = try makePlan()
        let strength = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        try plan.addWorkout(strength, on: .tuesday, today: today, now: now, in: context)
        let pump = try WorkoutTemplate.create(Fixture.bodyPump, now: now, in: context)
        try ScheduledWorkout.schedule(
            pump, on: Fixture.date(2026, 12, 22), at: LocalTime(hour: 18, minute: 0), now: now,
            in: context)

        let tuesday = try occurrences(on: Fixture.date(2026, 12, 22))
        #expect(
            tuesday.map { try? $0.snapshot().title } == [
                "Intervals", "Upper Body", "Thursday Class",
            ])
        #expect(tuesday.map(\.orderInDay) == [0, 1024, 2048])
        #expect(tuesday.last?.time == LocalTime(hour: 18, minute: 0))
        #expect(tuesday.last?.sourceEntryID == nil)
    }

    @Test func reconciliationIsIdempotent() throws {
        let (plan, _) = try makePlan()
        let before = try store.fetchAll(ScheduledWorkout.self).map(\.id).sorted {
            $0.uuidString < $1.uuidString
        }
        for _ in 0..<3 {
            #expect(
                try plan.reconcileOccurrences(today: today, now: now, in: context)
                    == ReconciliationSummary())
        }
        #expect(
            try store.fetchAll(ScheduledWorkout.self).map(\.id).sorted {
                $0.uuidString < $1.uuidString
            } == before)
    }

    @Test func pastOccurrencesAreNeverGenerated() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Started last week", from: Fixture.date(2026, 12, 14),
            to: Fixture.date(2026, 12, 31),
            now: now, in: context)
        try plan.addWorkout(template, on: .tuesday, today: today, now: now, in: context)
        #expect(
            sorted(plan).map(\.day) == [Fixture.date(2026, 12, 22), Fixture.date(2026, 12, 29)])
    }

    @Test func multiWeekCycleAnchoredMidWeek() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        // Starts on Thursday; cycle week 0 is the week of Monday 21 December.
        let plan = try TrainingPlan.create(
            name: "Two weeks", from: Fixture.date(2026, 12, 24), to: Fixture.date(2027, 1, 17),
            cycleLengthInWeeks: 2, now: now, in: context)
        try plan.addWorkout(
            template, weekIndex: 0, on: .monday, today: today, now: now, in: context)
        try plan.addWorkout(
            template, weekIndex: 1, on: .friday, today: today, now: now, in: context)
        #expect(
            sorted(plan).map(\.day) == [
                Fixture.date(2027, 1, 1), Fixture.date(2027, 1, 4), Fixture.date(2027, 1, 15),
            ])
    }

    // MARK: Changing single occurrences

    @Test func reschedulingOneOccurrenceLeavesTheRestAlone() throws {
        let (plan, _) = try makePlan()
        let all = sorted(plan)
        let moved = all[1]
        try moved.reschedule(
            to: Fixture.date(2026, 12, 31), at: LocalTime(hour: 7, minute: 0), now: now, in: context
        )

        #expect(moved.day == Fixture.date(2026, 12, 31))
        #expect(moved.originalDay == Fixture.date(2026, 12, 29))
        #expect(moved.isRescheduled)
        #expect(plan.entries?.first?.isoWeekday == ISOWeekday.tuesday.rawValue)
        #expect(
            sorted(plan).filter { $0.id != moved.id }.map(\.day) == [
                Fixture.date(2026, 12, 22), Fixture.date(2027, 1, 5), Fixture.date(2027, 1, 12),
            ])
        // Regenerating does not put it back or create a replacement.
        #expect(
            try plan.reconcileOccurrences(today: today, now: now, in: context)
                == ReconciliationSummary())
        #expect(try occurrences(on: Fixture.date(2026, 12, 29)).isEmpty)
    }

    @Test func customizingOneOccurrenceLeavesTemplateAndOthersAlone() throws {
        let (plan, template) = try makePlan()
        var easier = Fixture.intervals
        easier.title = "Easier Intervals"
        let target = sorted(plan)[0]
        try target.customize(easier, now: now, in: context)

        #expect(try target.snapshot().title == "Easier Intervals")
        #expect(target.isCustomized)
        #expect(try template.snapshot() == Fixture.intervals)
        #expect(sorted(plan).dropFirst().allSatisfy { (try? $0.snapshot()) == Fixture.intervals })
    }

    @Test func invalidCustomizationIsRejected() throws {
        let (plan, _) = try makePlan()
        var invalid = Fixture.intervals
        invalid.title = ""
        let target = sorted(plan)[0]
        #expect(throws: ValidationError.self) {
            try target.customize(invalid, now: now, in: context)
        }
        #expect(!target.isCustomized)
        #expect(!context.hasChanges)
    }

    @Test func skipUnskipAndCancel() throws {
        let (plan, _) = try makePlan()
        let first = sorted(plan)[0]
        try first.skip(now: now, in: context)
        #expect(first.calendarStatus(today: today) == .skipped)
        #expect(throws: SchedulingError.notPlanned(.skipped)) {
            try first.cancel(now: now, in: context)
        }
        try first.unskip(now: now, in: context)
        try first.cancel(now: now, in: context)
        #expect(first.calendarStatus(today: today) == .cancelled)
        #expect(throws: SchedulingError.notPlanned(.cancelled)) {
            try first.reschedule(to: today, at: nil, now: now, in: context)
        }
        // Cancelled occurrences are kept, so the plan does not bring them back.
        #expect(
            try plan.reconcileOccurrences(today: today, now: now, in: context)
                == ReconciliationSummary())
        #expect(plan.scheduledWorkouts?.count == 4)
    }

    @Test func startedOccurrencesCannotBeChanged() throws {
        let (plan, _) = try makePlan()
        let first = sorted(plan)[0]
        _ = try WorkoutSession.start(first, at: now, in: Fixture.berlin, context: context)
        #expect(throws: SchedulingError.alreadyStarted) { try first.skip(now: now, in: context) }
        #expect(throws: SchedulingError.alreadyStarted) {
            try first.reschedule(to: Fixture.date(2026, 12, 23), at: nil, now: now, in: context)
        }
        #expect(throws: SchedulingError.alreadyStarted) {
            try first.customize(Fixture.intervals, now: now, in: context)
        }
    }

    // MARK: Rest days

    @Test func restDaysCoexistWithWorkouts() throws {
        let (plan, _) = try makePlan()
        try plan.addRestDay(on: .sunday, today: today, now: now, in: context)
        let tuesday = Fixture.date(2026, 12, 22)
        try ScheduledWorkout.scheduleRestDay(on: tuesday, plan: plan, now: now, in: context)

        let onTuesday = try occurrences(on: tuesday)
        #expect(onTuesday.map(\.kind) == [.workout, .rest])
        let kinds = onTuesday.compactMap { occurrence in
            occurrence.calendarStatus(today: today).map { (occurrence.kind!, $0) }
        }
        #expect(DayKind(kinds) == .training(alsoMarkedAsRest: true))

        let sunday = try occurrences(on: Fixture.date(2026, 12, 27))
        #expect(sunday.map(\.kind) == [.rest])
        #expect(sunday.first?.snapshotData == nil)
        #expect(throws: SessionError.notAWorkout) {
            try WorkoutSession.start(sunday[0], at: now, in: Fixture.berlin, context: context)
        }
    }

    // MARK: Editing the pattern

    @Test func removingASlotKeepsHistoryAndTouchedOccurrences() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: Fixture.date(2026, 12, 7), to: Fixture.date(2027, 1, 17), now: now,
            in: context)
        // Created two weeks ago, so occurrences exist in the past.
        let entry = try plan.addWorkout(
            template, on: .tuesday, today: Fixture.date(2026, 12, 7), now: now, in: context)
        let all = sorted(plan)
        #expect(all.count == 6)
        let past = all[0]
        let completedPast = all[1]
        let skipped = all[2]
        let moved = all[3]
        let untouched = all[4]
        let customized = all[5]
        let pastSession = try WorkoutSession.start(
            completedPast, at: now, in: Fixture.berlin, context: context
        ).session
        try pastSession.finish(at: now, in: context)
        try skipped.skip(now: now, in: context)
        try moved.reschedule(to: Fixture.date(2027, 1, 1), at: nil, now: now, in: context)
        try customized.customize(Fixture.intervals, now: now, in: context)

        let summary = try plan.removeEntry(entry, today: today, now: now, in: context)

        #expect(summary == ReconciliationSummary(created: 0, updated: 0, removed: 1))
        let remaining = Set(try store.fetchAll(ScheduledWorkout.self).map(\.id))
        #expect(remaining == Set([past, completedPast, skipped, moved, customized].map(\.id)))
        #expect(!remaining.contains(untouched.id))
    }

    @Test func changingASlotsTemplateUpdatesUntouchedFutureOccurrences() throws {
        let (plan, _) = try makePlan()
        let strength = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let skipped = sorted(plan)[0]
        try skipped.skip(now: now, in: context)

        let entry = try #require(plan.entries?.first)
        let summary = try plan.changeTemplate(
            of: entry, to: strength, today: today, now: now, in: context)

        #expect(summary.updated == 3)
        #expect(try skipped.snapshot() == Fixture.intervals)
        #expect(sorted(plan).dropFirst().allSatisfy { (try? $0.snapshot()) == Fixture.strength })
    }

    // MARK: Snapshots and template edits

    @Test func editingATemplateDoesNotChangeScheduledWorkouts() throws {
        let (plan, template) = try makePlan()
        var changed = Fixture.intervals
        changed.title = "Harder Intervals"
        try template.update(to: changed, now: now, in: context)

        #expect(template.contentRevision == 1)
        #expect(sorted(plan).allSatisfy { (try? $0.snapshot()) == Fixture.intervals })
        #expect(sorted(plan).allSatisfy { $0.sourceTemplateRevision == 0 })

        // "Update template only" leaves them out of date; applying later reaches them.
        #expect(template.updateImpact(from: today, afterEditing: false).updated == 4)
        let applied = try template.applyToFutureOccurrences(from: today, now: now, in: context)
        #expect(applied.updated.count == 4)
        #expect(sorted(plan).allSatisfy { (try? $0.snapshot().title) == "Harder Intervals" })
        #expect(template.updateImpact(from: today, afterEditing: false).updated == 0)
    }

    @Test func applyingTemplateChangesUpdatesOnlyEligibleFutureOccurrences() throws {
        let template = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
        let plan = try TrainingPlan.create(
            name: "Plan", from: Fixture.date(2026, 12, 7), to: Fixture.date(2027, 1, 31), now: now,
            in: context)
        try plan.addWorkout(
            template, on: .tuesday, today: Fixture.date(2026, 12, 7), now: now, in: context)
        let all = sorted(plan)  // 8 Tuesdays from 8 December
        let past = all[0]
        let customized = all[2]
        let started = all[3]
        let skipped = all[4]
        let rescheduled = all[5]
        try customized.customize(Fixture.intervals, now: now, in: context)
        let session = try WorkoutSession.start(
            started, at: now, in: Fixture.berlin, context: context
        ).session
        try session.abandon(at: now, in: context)
        try skipped.skip(now: now, in: context)
        try rescheduled.reschedule(to: Fixture.date(2027, 1, 14), at: nil, now: now, in: context)

        // The count shown before the user chooses matches what the update does.
        let impact = template.updateImpact(from: today, afterEditing: true)
        #expect(
            impact
                == TemplateUpdateImpact(
                    updated: 3, keptCustomized: 1, keptStarted: 1, keptSkipped: 1, unreadable: 0))
        // Before any edit, nothing is out of date.
        #expect(template.updateImpact(from: today, afterEditing: false).updated == 0)

        var changed = Fixture.intervals
        changed.title = "Harder Intervals"
        let result = try template.updateAndApplyToFutureOccurrences(
            changed, today: today, now: now, in: context)
        #expect(result.updated.count == impact.updated)

        let expected = [rescheduled, all[6], all[7]].map(\.id)
        #expect(Set(result.updated) == Set(expected))
        #expect(result.unreadable.isEmpty)
        for occurrence in all {
            let title = try occurrence.snapshot().title
            #expect(title == (expected.contains(occurrence.id) ? "Harder Intervals" : "Intervals"))
        }
        #expect(rescheduled.sourceTemplateRevision == 1)
        #expect(past.sourceTemplateRevision == 0)
        #expect(try session.snapshot() == Fixture.intervals)
        // Nothing left to apply.
        #expect(template.eligibleOccurrences(from: today).isEmpty)
    }

    @Test func applyingTemplateChangesNeverOverwritesAnUnreadableSnapshot() throws {
        let (plan, template) = try makePlan()
        let unreadable = sorted(plan)[0]
        let futureFormat = Data(#"{"formatVersion":99,"payload":{}}"#.utf8)
        try context.commit { unreadable.snapshotData = futureFormat }

        let impact = template.updateImpact(from: today, afterEditing: true)
        #expect(impact.updated == 3 && impact.unreadable == 1)

        var changed = Fixture.intervals
        changed.title = "Harder Intervals"
        let result = try template.updateAndApplyToFutureOccurrences(
            changed, today: today, now: now, in: context)

        #expect(result.unreadable == [unreadable.id])
        #expect(result.updated.count == 3)
        #expect(unreadable.snapshotData == futureFormat)
        #expect(throws: PayloadError.unsupportedFormatVersion(99)) { try unreadable.snapshot() }
    }

    @Test func invalidTemplateEditChangesNothing() throws {
        let (plan, template) = try makePlan()
        var invalid = Fixture.intervals
        invalid.activity = .strength
        #expect(throws: ValidationError.self) {
            try template.updateAndApplyToFutureOccurrences(
                invalid, today: today, now: now, in: context)
        }
        #expect(template.contentRevision == 0)
        #expect(try template.snapshot() == Fixture.intervals)
        #expect(sorted(plan).allSatisfy { (try? $0.snapshot()) == Fixture.intervals })
    }

    /// `contentRevision` counts successful content edits; each occurrence records the
    /// revision its snapshot was taken from.
    @Test func templateRevisionTracking() throws {
        let (plan, template) = try makePlan()
        #expect(template.contentRevision == 0)
        #expect(sorted(plan).allSatisfy { $0.sourceTemplateRevision == 0 })

        var edited = Fixture.intervals
        edited.notes = "Version 1"
        try template.update(to: edited, now: now, in: context)
        edited.notes = "Version 2"
        try template.update(to: edited, now: now, in: context)
        var invalid = edited
        invalid.title = ""
        #expect(throws: ValidationError.self) {
            try template.update(to: invalid, now: now, in: context)
        }
        #expect(template.contentRevision == 2)

        let later = try ScheduledWorkout.schedule(
            template, on: Fixture.date(2027, 1, 14), now: now, in: context)
        #expect(later.sourceTemplateRevision == 2)
        #expect(
            Set(template.eligibleOccurrences(from: today).map(\.id)) == Set(sorted(plan).map(\.id)))

        try template.applyToFutureOccurrences(from: today, now: now, in: context)
        #expect(sorted(plan).allSatisfy { $0.sourceTemplateRevision == 2 })
        #expect(sorted(plan).allSatisfy { (try? $0.snapshot().notes) == "Version 2" })
        #expect(template.eligibleOccurrences(from: today).isEmpty)
    }

    /// An occurrence with a value this app cannot read (written by a newer version) is
    /// neither duplicated nor changed nor removed by regeneration.
    @Test func unreadableOccurrenceIsNotDuplicatedOrRemoved() throws {
        let (plan, _) = try makePlan()
        let future = sorted(plan)[1]
        try context.commit { future.kindRaw = "intervalBlock" }

        #expect(
            try plan.reconcileOccurrences(today: today, now: now, in: context)
                == ReconciliationSummary())
        #expect(try occurrences(on: Fixture.date(2026, 12, 29)).map(\.id) == [future.id])

        let entry = try #require(plan.entries?.first)
        try plan.removeEntry(entry, today: today, now: now, in: context)
        #expect(try store.fetchAll(ScheduledWorkout.self).map(\.id) == [future.id])
        #expect(future.kindRaw == "intervalBlock")
    }

    // MARK: Removing templates

    @Test func templateInUseIsArchivedAndStillUsable() throws {
        let (plan, template) = try makePlan()
        #expect(try template.remove(today: today, now: now, in: context) == .archived)
        #expect(template.isArchived)
        #expect(try store.fetchAll(WorkoutTemplate.self).count == 1)

        // The plan keeps generating occurrences from the archived template.
        let summary = try plan.changePeriod(
            from: today, to: Fixture.date(2027, 1, 31), today: today, now: now, in: context)
        #expect(summary.created == 2)
        #expect(sorted(plan).allSatisfy { (try? $0.snapshot()) == Fixture.intervals })
    }

    @Test func templateUsedOnlyByHistoryIsDeleted() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let past = try ScheduledWorkout.schedule(
            template, on: Fixture.date(2026, 12, 14), now: now, in: context)
        let session = try WorkoutSession.startAdHoc(
            template, at: now, in: Fixture.berlin, context: context)
        try session.finish(at: now, in: context)
        let templateID = template.id

        #expect(try template.remove(today: today, now: now, in: context) == .deleted)
        #expect(try store.fetchAll(WorkoutTemplate.self).isEmpty)
        #expect(try past.snapshot() == Fixture.strength)
        #expect(past.sourceTemplateID == templateID)
        #expect(try session.snapshot() == Fixture.strength)
        #expect(session.sourceTemplateID == templateID)
    }

    @Test func templateOfAnEndedPlanIsDeleted() throws {
        let template = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
        let ended = try TrainingPlan.create(
            name: "Ended", from: Fixture.date(2026, 11, 2), to: Fixture.date(2026, 11, 29),
            now: now,
            in: context)
        try ended.addWorkout(
            template, on: .monday, today: Fixture.date(2026, 11, 2), now: now, in: context)
        #expect(try template.remove(today: today, now: now, in: context) == .deleted)
        #expect(ended.scheduledWorkouts?.count == 4)
        #expect(
            ended.scheduledWorkouts?.allSatisfy { (try? $0.snapshot()) == Fixture.strength } == true
        )
    }
}
