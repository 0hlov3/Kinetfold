import Foundation
import Testing

@testable import Kinetfold

/// Editing operations address elements by ID, keep IDs when moving, and never edit the
/// wrong element after a reorder.
struct WorkoutEditingTests {
    /// `#expect` cannot call mutating methods (it evaluates its argument in a closure).
    private func check(_ condition: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(condition, sourceLocation: sourceLocation)
    }

    /// warm-up (1), repeat (2: active 3, recovery 4), cooldown (5).
    private var workout: EnduranceWorkout { Fixture.intervals.content.endurance! }

    private func ids(_ workout: EnduranceWorkout) -> [UUID] { workout.blocks.map(\.id) }

    private func repeatStepIDs(_ workout: EnduranceWorkout, _ id: UUID = Fixture.id(2)) -> [UUID] {
        workout.repeatBlock(id: id)?.steps.map(\.id) ?? []
    }

    @Test func findsStepsAnywhere() {
        #expect(workout.step(id: Fixture.id(1))?.phase == .warmUp)
        #expect(workout.step(id: Fixture.id(4))?.phase == .recovery)
        #expect(workout.step(id: Fixture.id(2)) == nil)  // a repeat block, not a step
        #expect(workout.location(ofStep: Fixture.id(3)) == .inRepeat(Fixture.id(2)))
        #expect(workout.location(ofStep: Fixture.id(5)) == .topLevel)
        #expect(workout.location(ofStep: Fixture.id(99)) == nil)
    }

    @Test func editAfterReorderChangesTheRightStep() throws {
        var workout = workout
        // Move the cooldown to the top, then edit "the cooldown" by its ID.
        check(workout.moveElement(id: Fixture.id(5), by: -2))
        #expect(ids(workout) == [Fixture.id(5), Fixture.id(1), Fixture.id(2)])
        var cooldown = try #require(workout.step(id: Fixture.id(5)))
        cooldown.goal = .time(seconds: 300)
        check(workout.replaceStep(cooldown))

        #expect(workout.step(id: Fixture.id(5))?.goal == .time(seconds: 300))
        #expect(workout.step(id: Fixture.id(1))?.goal == .time(seconds: 600))
    }

    @Test func editInsideRepeatAfterReorderChangesTheRightStep() throws {
        var workout = workout
        check(workout.moveElement(id: Fixture.id(4), by: -1))
        #expect(repeatStepIDs(workout) == [Fixture.id(4), Fixture.id(3)])
        var recovery = try #require(workout.step(id: Fixture.id(4)))
        recovery.notes = "walk"
        check(workout.replaceStep(recovery))
        #expect(workout.step(id: Fixture.id(4))?.notes == "walk")
        #expect(workout.step(id: Fixture.id(3))?.notes == "")
    }

    @Test func editingARemovedStepChangesNothing() throws {
        var workout = workout
        let step = try #require(workout.step(id: Fixture.id(1)))
        check(workout.removeElement(id: Fixture.id(1)))
        let before = workout
        check(!workout.replaceStep(step))
        #expect(workout == before)
    }

    @Test func movesStayInRange() {
        var workout = workout
        check(!workout.moveElement(id: Fixture.id(1), by: -1))
        check(!workout.moveElement(id: Fixture.id(5), by: 1))
        check(!workout.moveElement(id: Fixture.id(3), by: -1))
        check(!workout.moveElement(id: Fixture.id(99), by: 1))
        #expect(workout == self.workout)
        #expect(workout.canMoveElement(id: Fixture.id(1), by: 1))
        #expect(!workout.canMoveElement(id: Fixture.id(1), by: -1))
    }

    @Test func removesTopLevelAndNestedElements() {
        var workout = workout
        check(workout.removeElement(id: Fixture.id(3)))
        #expect(repeatStepIDs(workout) == [Fixture.id(4)])
        check(workout.removeElement(id: Fixture.id(2)))
        #expect(ids(workout) == [Fixture.id(1), Fixture.id(5)])
        check(!workout.removeElement(id: Fixture.id(4)))
    }

    @Test func moveIntoAndOutOfRepeatKeepsIDs() throws {
        var workout = workout
        // The cooldown follows the repeat block, so it can move into it.
        #expect(workout.canMoveStepIntoPrecedingRepeat(id: Fixture.id(5)))
        #expect(!workout.canMoveStepIntoPrecedingRepeat(id: Fixture.id(1)))
        check(workout.moveStepIntoPrecedingRepeat(id: Fixture.id(5)))
        #expect(ids(workout) == [Fixture.id(1), Fixture.id(2)])
        #expect(repeatStepIDs(workout) == [Fixture.id(3), Fixture.id(4), Fixture.id(5)])

        // Out again: below the block, because it is not the first step.
        check(workout.moveStepOutOfRepeat(id: Fixture.id(5)))
        #expect(workout == self.workout)

        // The first step moves out above the block.
        check(workout.moveStepOutOfRepeat(id: Fixture.id(3)))
        #expect(ids(workout) == [Fixture.id(1), Fixture.id(3), Fixture.id(2), Fixture.id(5)])
        // The last step leaves no empty block behind.
        check(workout.moveStepOutOfRepeat(id: Fixture.id(4)))
        #expect(ids(workout) == [Fixture.id(1), Fixture.id(3), Fixture.id(4), Fixture.id(5)])
        #expect(workout.step(id: Fixture.id(4))?.goal == .time(seconds: 120))
        check(!workout.moveStepOutOfRepeat(id: Fixture.id(4)))
    }

    @Test func upsertAppendsNewStepsAtTheirLocation() {
        var workout = workout
        let new = WorkoutStep(id: Fixture.id(6), phase: .rest, goal: .open)
        check(workout.upsertStep(new, at: .inRepeat(Fixture.id(2))))
        #expect(repeatStepIDs(workout).last == Fixture.id(6))
        // Upserting again replaces it in place, wherever the location says.
        var changed = new
        changed.notes = "x"
        check(workout.upsertStep(changed, at: .topLevel))
        #expect(repeatStepIDs(workout).last == Fixture.id(6))
        #expect(workout.step(id: Fixture.id(6))?.notes == "x")
        check(
            !workout.upsertStep(
                WorkoutStep(id: Fixture.id(7), phase: .rest, goal: .open),
                at: .inRepeat(Fixture.id(99))))
    }

    @Test func exerciseEditsAfterReorderChangeTheRightExercise() throws {
        var workout = try #require(Fixture.strength.content.strength)
        check(workout.moveExercise(id: Fixture.id(13), by: -2))
        #expect(workout.exercises.map(\.id) == [Fixture.id(13), Fixture.id(11), Fixture.id(12)])
        var press = try #require(workout.exercise(id: Fixture.id(13)))
        press.weightKilograms = 32.5
        workout.upsertExercise(press)
        #expect(workout.exercises.map(\.id) == [Fixture.id(13), Fixture.id(11), Fixture.id(12)])
        #expect(workout.exercise(id: Fixture.id(13))?.weightKilograms == 32.5)
        #expect(workout.exercise(id: Fixture.id(11))?.weightKilograms == 60)
        check(workout.removeExercise(id: Fixture.id(11)))
        check(!workout.removeExercise(id: Fixture.id(11)))
    }

    @Test func freshIdentifiersAreNewAndUniqueButKeepDefinitions() throws {
        let original = Fixture.intervals.content
        let copy = original.withFreshIdentifiers()
        let originalIDs = Set(allIDs(original))
        let copyIDs = allIDs(copy)
        #expect(copyIDs.count == originalIDs.count)
        #expect(Set(copyIDs).count == copyIDs.count)
        #expect(originalIDs.isDisjoint(with: copyIDs))
        #expect(EnduranceSummary(copy.endurance!) == EnduranceSummary(original.endurance!))

        let strength = Fixture.strength.content.withFreshIdentifiers()
        let exercises = try #require(strength.strength?.exercises)
        #expect(exercises.map(\.exerciseDefinitionID) == [Fixture.benchPressDefinition, nil, nil])
        #expect(exercises.map(\.name) == ["Bench Press", "Pull-up", "Overhead Press"])
        #expect(
            Set(exercises.map(\.id)).isDisjoint(with: [
                Fixture.id(11), Fixture.id(12), Fixture.id(13),
            ]))
    }

    private func allIDs(_ content: WorkoutContent) -> [UUID] {
        content.endurance?.blocks.flatMap { block -> [UUID] in
            switch block {
            case .step(let step): [step.id]
            case .repeated(let repeatBlock): [repeatBlock.id] + repeatBlock.steps.map(\.id)
            }
        } ?? []
    }

    @Test func contentKindSwitching() throws {
        let general = WorkoutContent.general(GeneralWorkout(plannedDurationSeconds: 60))
        #expect(general.losesInformation(switchingTo: .strength))
        #expect(!WorkoutContent.general(GeneralWorkout()).losesInformation(switchingTo: .strength))
        #expect(!general.losesInformation(switchingTo: .general))
        #expect(Fixture.strength.content.losesInformation(switchingTo: .general))
        #expect(!WorkoutContent.empty(.strength).losesInformation(switchingTo: .general))

        var draft = WorkoutDraft(Fixture.bodyPump)
        #expect(draft.hasPlannedDuration)
        draft.switchContent(to: .strength)
        #expect(draft.content == .strength(StrengthWorkout(exercises: [])))
        draft.switchContent(to: .general)
        #expect(!draft.hasPlannedDuration)
        #expect(try draft.makeSnapshot().get().content == .general(GeneralWorkout()))
    }

    @Test(arguments: ActivityKind.allCases)
    func starterWorkoutsNeedOnlyAName(activity: ActivityKind) {
        var starter = WorkoutSnapshot.starter(for: activity)
        #expect(starter.title.isEmpty)
        starter.title = "Name"
        if activity == .custom { starter.customActivityName = "Yoga" }
        let codes = starter.validate().map(\.code)
        // A strength workout needs at least one exercise; the others are complete.
        #expect(codes == (activity == .strength ? [.emptyWorkout] : []))
    }

    @Test func defaultStepsAndBlocksAreValid() {
        for activity in [ActivityKind.running, .cycling] {
            let steps = StepPhase.allCases.map { WorkoutStep.makeDefault(phase: $0, for: activity) }
            let workout = WorkoutSnapshot(
                title: "x", activity: activity,
                content: .endurance(
                    EnduranceWorkout(
                        blocks: steps.map(EnduranceBlock.step)
                            + [.repeated(.makeDefault(for: activity))])))
            #expect(workout.validate().isEmpty)
        }
    }
}
