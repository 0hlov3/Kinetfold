import Foundation
import Testing

@testable import Kinetfold

struct WorkoutSummaryTests {
    private func summary(_ blocks: [EnduranceBlock]) -> EnduranceSummary {
        EnduranceSummary(EnduranceWorkout(blocks: blocks))
    }

    private func step(_ goal: StepGoal, _ target: IntensityTarget? = nil) -> WorkoutStep {
        WorkoutStep(phase: .active, goal: goal, target: target)
    }

    /// 10 min, 5 × (1000 m, 2 min), 10 min: the recovery runs after the fifth interval too,
    /// so there are 5 recoveries (10 min), not 4.
    @Test func repeatBlocksCountEveryRepetitionIncludingTheLastRecovery() throws {
        let summary = EnduranceSummary(Fixture.intervals.content.endurance!)
        #expect(summary.timedSeconds == 600 + 5 * 120 + 600)
        #expect(summary.distanceMeters == 5000)
        #expect(summary.timedStepCount == 7)
        #expect(summary.distanceStepCount == 5)
        #expect(summary.stepCount == 12)
        #expect(summary.stepCount == (try Fixture.intervals.content.endurance!.expanded().count))
        // Mixed goals: neither time nor distance is a total.
        #expect(summary.totalDurationSeconds == nil)
        #expect(summary.totalDistanceMeters == nil)
        // The intervals have a heart rate target, not a pace, so no estimate either.
        #expect(summary.estimatedDurationSeconds == nil)
    }

    @Test func onlyTimedStepsGiveAnExactDuration() {
        let summary = summary([
            .step(step(.time(seconds: 600))),
            .repeated(RepeatBlock(count: 3, steps: [step(.time(seconds: 60))])),
        ])
        #expect(summary.totalDurationSeconds == 780)
        #expect(summary.totalDistanceMeters == nil)
        #expect(summary.estimatedDurationSeconds == nil)
    }

    @Test func onlyDistanceStepsGiveAnExactDistance() {
        let summary = summary([.step(step(.distance(meters: 10_000)))])
        #expect(summary.totalDistanceMeters == 10_000)
        #expect(summary.totalDurationSeconds == nil)
    }

    @Test func paceTargetsAllowAnEstimatedDuration() {
        let pace = IntensityTarget.pace(
            fastestSecondsPerKilometer: 230, slowestSecondsPerKilometer: 250)
        let summary = summary([
            .step(step(.time(seconds: 600))),
            .repeated(RepeatBlock(count: 2, steps: [step(.distance(meters: 1000), pace)])),
        ])
        // 600 s + 2 km at 240 s/km.
        let expected: Double = 600 + 480
        #expect(summary.estimatedDurationSeconds == expected)
        #expect(summary.totalDurationSeconds == nil)
    }

    @Test func aDistanceStepWithoutPacePreventsAnEstimate() {
        let pace = IntensityTarget.pace(
            fastestSecondsPerKilometer: 300, slowestSecondsPerKilometer: 300)
        let summary = summary([
            .step(step(.distance(meters: 1000), pace)),
            .step(step(.distance(meters: 1000), .heartRateZone(2))),
            .step(step(.time(seconds: 60))),
        ])
        #expect(summary.estimatedDurationSeconds == nil)
    }

    @Test func openStepsPreventEveryTotal() {
        let pace = IntensityTarget.pace(
            fastestSecondsPerKilometer: 300, slowestSecondsPerKilometer: 300)
        let timedAndOpen = summary([.step(step(.time(seconds: 600))), .step(step(.open))])
        #expect(timedAndOpen.totalDurationSeconds == nil)
        #expect(timedAndOpen.timedSeconds == 600)
        #expect(timedAndOpen.openStepCount == 1)
        let distanceAndOpen = summary([
            .step(step(.distance(meters: 1000), pace)), .step(step(.open)),
        ])
        #expect(distanceAndOpen.totalDistanceMeters == nil)
        #expect(distanceAndOpen.estimatedDurationSeconds == nil)
    }

    @Test func emptyWorkoutHasNoTotals() {
        let empty = summary([])
        #expect(empty.stepCount == 0)
        #expect(empty.totalDurationSeconds == nil)
        #expect(empty.totalDistanceMeters == nil)
    }

    @Test func strengthSummaryCountsSets() {
        let summary = StrengthSummary(Fixture.strength.content.strength!)
        #expect(summary.exerciseCount == 3)
        #expect(summary.setCount == 8)
    }
}
