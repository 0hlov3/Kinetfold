import Foundation
import SwiftData
import Testing

@testable import Kinetfold

/// Reordering and replacing individual occurrences, and how plans and reconciliation
/// treat them afterwards, against a real store.
@MainActor
struct OccurrenceOperationsTests {
    private let store: TestStore
    private var context: ModelContext { store.context }
    private let now = TestClock.now
    private let today = TestClock.today  // Monday, 21 December 2026

    private let run: WorkoutTemplate
    private let lift: WorkoutTemplate
    private let pump: WorkoutTemplate

    init() throws {
        store = try TestStore()
        run = try WorkoutTemplate.create(Fixture.intervals, now: TestClock.now, in: store.context)
        lift = try WorkoutTemplate.create(Fixture.strength, now: TestClock.now, in: store.context)
        pump = try WorkoutTemplate.create(Fixture.bodyPump, now: TestClock.now, in: store.context)
    }

    // MARK: Helpers

    /// Four weeks from today.
    private func weeklyDraft(_ slots: [PlanDraft.Slot], name: String = "Base") -> PlanDraft {
        PlanDraft(
            name: name, startDay: today, endDay: Fixture.date(2027, 1, 17), weekStart: .monday,
            slots: slots)
    }

    /// The day's occurrences on the schedule, in display order.
    private func day(_ day: LocalDate) throws -> [ScheduledWorkout] {
        let key = day.dayKey
        return try context.fetch(
            FetchDescriptor<ScheduledWorkout>(predicate: #Predicate { $0.dayKey == key })
        )
        .filter { $0.planningStatus != .cancelled }
        .sorted { $0.dayOrderKey < $1.dayOrderKey }
    }

    private func title(_ occurrence: ScheduledWorkout) -> String? {
        try? occurrence.snapshot().title
    }

    // MARK: Reordering

    @Test func movingMarksOnlyTheMovedOccurrence() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday), .workout(lift.id, on: .monday)]),
            to: nil, today: today, now: now, in: context
        ).plan
        let added = try ScheduledWorkout.schedule(pump, on: today, now: now, in: context)
        let before = try day(today)
        #expect(before.map(title) == ["Intervals", "Upper Body", "Thursday Class"])
        #expect(before.map(\.orderInDay) == [0, 1024, 2048])

        try added.move(toPosition: 1, now: now, in: context)

        let after = try day(today)
        #expect(after.map(title) == ["Intervals", "Thursday Class", "Upper Body"])
        #expect(after.map(\.orderInDay) == [0, 512, 1024])
        #expect(added.isRescheduled)
        let planned = after.filter { $0.plan != nil }
        #expect(planned.allSatisfy { $0.isUntouched && !$0.isRescheduled })

        // Reconciliation keeps the arrangement and changes nothing.
        let summary = try plan.reconcileOccurrences(today: today, now: now, in: context)
        #expect(summary == ReconciliationSummary())
        #expect(try day(today).map(\.id) == after.map(\.id))
    }

    /// Moving into the same place again and again until no integer gap is left: the day
    /// is renumbered, the order stays exactly what the user made, the plan's other
    /// workouts are not marked as moved, and later plan changes still reach them.
    @Test func repeatedReorderingKeepsNeighborsUntouched() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday), .workout(lift.id, on: .monday)]),
            to: nil, today: today, now: now, in: context
        ).plan
        let added = try (0..<12).map { _ in
            try ScheduledWorkout.schedule(pump, on: today, now: now, in: context)
        }
        let (first, second) = try {
            let planned = try day(today).filter { $0.plan != nil }
            return (planned[0], planned[1])
        }()
        var expected = try day(today).map(\.id)
        var sawRenumbering = false
        for occurrence in added {
            let neighbor = second.orderInDay
            try occurrence.move(toPosition: 1, now: now, in: context)
            if second.orderInDay != neighbor { sawRenumbering = true }
            expected.removeAll { $0 == occurrence.id }
            expected.insert(occurrence.id, at: 1)
            #expect(try day(today).map(\.id) == expected)
        }
        #expect(sawRenumbering)
        #expect(first.isUntouched && second.isUntouched)
        #expect(added.allSatisfy { $0.isRescheduled })

        // Reconciliation, and a restart of the plan's reconciliation, change nothing.
        #expect(try plan.reconcileOccurrences(today: today, now: now, in: context) == .init())
        #expect(
            try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
                .failures.isEmpty)
        #expect(try day(today).map(\.id) == expected)

        // A later change to the plan's time and template still reaches the neighbors, in
        // place, without moving them.
        var draft = try #require(PlanDraft(plan))
        draft.slots[0].time = LocalTime(hour: 7, minute: 0)
        draft.slots[1].templateID = pump.id
        let saved = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)
        #expect(saved.summary.updated == 8)  // both slots, four Mondays
        #expect(first.time == LocalTime(hour: 7, minute: 0))
        #expect(title(second) == "Thursday Class")
        #expect(try day(today).map(\.id) == expected)
    }

    /// Two plans and a workout added by hand on the same day. The plans' first workouts
    /// have the same value; moving the hand-added one between them renumbers the day
    /// without marking either plan's workout, and the order survives reconciliation of
    /// both plans and a restart.
    @Test func severalPlansAndHandAddedWorkoutsShareADay() throws {
        try withTemporaryDirectory { directory in
            let url = directory.appending(path: "Kinetfold.store")
            var expected: [UUID] = []
            do {
                let container = try KinetfoldStore.makeContainer(at: .file(url))
                let context = container.mainContext
                let run = try WorkoutTemplate.create(Fixture.intervals, now: now, in: context)
                let lift = try WorkoutTemplate.create(Fixture.strength, now: now, in: context)
                let pump = try WorkoutTemplate.create(Fixture.bodyPump, now: now, in: context)
                try TrainingPlan.save(
                    weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
                    in: context)
                try TrainingPlan.save(
                    weeklyDraft([.workout(lift.id, on: .monday)], name: "Strength"), to: nil,
                    today: today, now: now.addingTimeInterval(1), in: context)
                let added = try ScheduledWorkout.schedule(pump, on: today, now: now, in: context)

                let key = today.dayKey
                func day() throws -> [ScheduledWorkout] {
                    try context.fetch(
                        FetchDescriptor<ScheduledWorkout>(
                            predicate: #Predicate { $0.dayKey == key })
                    ).sorted { $0.dayOrderKey < $1.dayOrderKey }
                }
                #expect(try day().map(\.orderInDay) == [0, 0, 1024])
                try added.move(toPosition: 1, now: now, in: context)
                expected = try day().map(\.id)
                #expect(
                    try day().compactMap { try? $0.snapshot().title } == [
                        "Intervals", "Thursday Class", "Upper Body",
                    ])
                #expect(try day().filter { $0.plan != nil }.allSatisfy(\.isUntouched))
                let result = try TrainingPlan.reconcileActivePlans(
                    today: today, now: now, in: context)
                #expect(result.reconciledPlanIDs.count == 2)
                #expect(try day().map(\.id) == expected)
            }

            let container = try KinetfoldStore.makeContainer(at: .file(url))
            let context = container.mainContext
            _ = try TrainingPlan.reconcileActivePlans(today: today, now: now, in: context)
            let key = today.dayKey
            let reopened = try context.fetch(
                FetchDescriptor<ScheduledWorkout>(predicate: #Predicate { $0.dayKey == key })
            ).sorted { $0.dayOrderKey < $1.dayOrderKey }
            #expect(reopened.map(\.id) == expected)
        }
    }

    /// Reordering a plan's slots in the editor after the user arranged the day: the
    /// plan's untouched workouts swap the places they had, a workout the user moved
    /// stays where it is, and nothing the user did is undone.
    @Test func reorderingSlotsAfterManualMovesKeepsTheUsersDecisions() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([
                .workout(run.id, on: .monday), .workout(lift.id, on: .monday),
                .workout(pump.id, on: .monday),
            ]),
            to: nil, today: today, now: now, in: context
        ).plan
        let added = try ScheduledWorkout.schedule(run, on: today, now: now, in: context)
        try added.move(toPosition: 1, now: now, in: context)
        #expect(
            try day(today).map(title) == [
                "Intervals", "Intervals", "Upper Body", "Thursday Class",
            ])
        #expect(try day(today)[1].id == added.id)

        var draft = try #require(PlanDraft(plan))
        let pumpSlot = draft.slots[2].id
        draft.moveSlot(id: pumpSlot, toPositionInDay: 0)
        let preview = try TrainingPlan.preview(draft, of: plan, today: today, in: context)
        let saved = try TrainingPlan.save(draft, to: plan, today: today, now: now, in: context)
        #expect(saved.summary == preview.summary)
        #expect(saved.summary.created == 0 && saved.summary.removed == 0)

        // The plan's workouts take the plan's new order in the places they had (0, 1024,
        // 2048); the hand-added workout keeps its value (512), so it stays second.
        #expect(
            try day(today).map(title) == [
                "Thursday Class", "Intervals", "Intervals", "Upper Body",
            ])
        #expect(try day(today)[1].id == added.id)
        #expect(saved.summary.updated == 12)  // three slots, four Mondays
        #expect(added.orderInDay == 512)
        #expect(try day(today).filter { $0.plan != nil }.allSatisfy(\.isUntouched))
        // Saving again changes nothing.
        let again = try TrainingPlan.save(
            try #require(PlanDraft(plan)), to: plan, today: today, now: now, in: context)
        #expect(again.summary == ReconciliationSummary())
    }

    @Test func cancelledAndStartedOccurrencesCannotBeMoved() throws {
        let first = try ScheduledWorkout.schedule(run, on: today, now: now, in: context)
        let second = try ScheduledWorkout.schedule(lift, on: today, now: now, in: context)
        try second.cancel(now: now, in: context)
        #expect(throws: SchedulingError.notPlanned(.cancelled)) {
            try second.move(toPosition: 0, now: now, in: context)
        }
        guard
            case .started = try WorkoutSession.start(
                first, at: now, in: Fixture.berlin, context: context)
        else {
            Issue.record("Expected a new session")
            return
        }
        #expect(throws: SchedulingError.alreadyStarted) {
            try first.move(toPosition: 1, now: now, in: context)
        }
    }

    // MARK: Replacing

    /// A plan's workout replaced for one day keeps the replacement through
    /// reconciliation and through updates of either template.
    @Test func replacingAPlannedWorkoutSurvivesThePlanAndTemplateUpdates() throws {
        let plan = try TrainingPlan.save(
            weeklyDraft([.workout(run.id, on: .monday)]), to: nil, today: today, now: now,
            in: context
        ).plan
        let occurrence = try #require(try day(today).first)
        try occurrence.replace(with: lift, now: now, in: context)
        #expect(occurrence.isCustomized)
        #expect(occurrence.template?.id == lift.id)
        #expect(title(occurrence) == "Upper Body")

        #expect(try plan.reconcileOccurrences(today: today, now: now, in: context) == .init())
        #expect(title(occurrence) == "Upper Body")

        var changedRun = Fixture.intervals
        changedRun.title = "Intervals 2"
        var changedLift = Fixture.strength
        changedLift.title = "Upper Body 2"
        let runUpdate = try run.updateAndApplyToFutureOccurrences(
            changedRun, today: today, now: now, in: context)
        let liftUpdate = try lift.updateAndApplyToFutureOccurrences(
            changedLift, today: today, now: now, in: context)
        #expect(!runUpdate.updated.contains(occurrence.id))
        #expect(!liftUpdate.updated.contains(occurrence.id))
        #expect(title(occurrence) == "Upper Body")
        // The other Mondays follow the plan's template.
        #expect(runUpdate.updated.count == 3)
    }

    /// A workout added by hand that is replaced simply follows its new template.
    @Test func replacingAHandAddedWorkoutFollowsTheNewTemplate() throws {
        let occurrence = try ScheduledWorkout.schedule(run, on: today, now: now, in: context)
        try occurrence.replace(with: lift, now: now, in: context)
        #expect(!occurrence.isCustomized)
        var changed = Fixture.strength
        changed.title = "Upper Body 2"
        let update = try lift.updateAndApplyToFutureOccurrences(
            changed, today: today, now: now, in: context)
        #expect(update.updated == [occurrence.id])
        #expect(title(occurrence) == "Upper Body 2")
    }

    @Test func restDaysAndSkippedWorkoutsCannotBeReplaced() throws {
        let rest = try ScheduledWorkout.scheduleRestDay(on: today, now: now, in: context)
        #expect(throws: SchedulingError.notAWorkout) {
            try rest.replace(with: lift, now: now, in: context)
        }
        let skipped = try ScheduledWorkout.schedule(run, on: today, now: now, in: context)
        try skipped.skip(now: now, in: context)
        #expect(throws: SchedulingError.notPlanned(.skipped)) {
            try skipped.replace(with: lift, now: now, in: context)
        }
        #expect(title(skipped) == "Intervals")
    }
}
