import Foundation
import Testing

@testable import Kinetfold

struct EnduranceExpansionTests {
    private var intervals: EnduranceWorkout {
        guard case .endurance(let workout) = Fixture.intervals.content else {
            preconditionFailure("Fixture.intervals is an endurance workout")
        }
        return workout
    }

    @Test func expandsRepeatBlocksInOrder() throws {
        let steps = try intervals.expanded()
        #expect(steps.count == 12)
        #expect(intervals.expandedStepCount == 12)
        #expect(
            steps.map(\.step.phase) == [.warmUp]
                + Array(repeating: [.active, .recovery], count: 5).flatMap { $0 } + [.coolDown])
        #expect(steps[1].id == ExpandedStepID(stepID: Fixture.id(3), repetition: 1))
        #expect(steps[9].id == ExpandedStepID(stepID: Fixture.id(3), repetition: 5))
        #expect(steps[9].repetitionCount == 5)
        #expect(steps[9].repeatBlockID == Fixture.id(2))
    }

    /// Every step of the block runs in every repetition, including the recovery after
    /// the last interval.
    @Test func recoveryRunsAfterTheFinalRepetition() throws {
        let steps = try intervals.expanded()
        #expect(steps[10].id == ExpandedStepID(stepID: Fixture.id(4), repetition: 5))
        #expect(steps[10].step.phase == .recovery)
        #expect(steps[11].step.phase == .coolDown)
    }

    @Test func expandedIdentitiesAreUniqueAndStable() throws {
        let first = try intervals.expanded()
        #expect(Set(first.map(\.id)).count == first.count)
        #expect(try intervals.expanded().map(\.id) == first.map(\.id))
    }

    @Test func expansionIsBounded() {
        let huge = EnduranceWorkout(blocks: [
            .repeated(
                RepeatBlock(
                    id: Fixture.id(1), count: 100,
                    steps: (0..<20).map { _ in WorkoutStep(phase: .active, goal: .open) }))
        ])
        #expect(throws: ExpansionError.tooManySteps(2000)) { try huge.expanded() }

        let overflowing = EnduranceWorkout(blocks: [
            .repeated(
                RepeatBlock(
                    count: .max,
                    steps: [WorkoutStep(phase: .active, goal: .open)] + [
                        WorkoutStep(phase: .active, goal: .open)
                    ])),
            .step(WorkoutStep(phase: .coolDown, goal: .open)),
        ])
        #expect(overflowing.expandedStepCount == .max)

        let invalidCount = EnduranceWorkout(blocks: [
            .repeated(
                RepeatBlock(
                    id: Fixture.id(2), count: 0, steps: [WorkoutStep(phase: .active, goal: .open)]))
        ])
        #expect(throws: ExpansionError.repeatCountOutOfRange(Fixture.id(2))) {
            try invalidCount.expanded()
        }
    }
}
