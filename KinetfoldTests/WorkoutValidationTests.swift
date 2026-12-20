import Foundation
import Testing

@testable import Kinetfold

struct WorkoutValidationTests {
    private func run(_ step: WorkoutStep, activity: ActivityKind = .running) -> WorkoutSnapshot {
        WorkoutSnapshot(
            title: "Test", activity: activity,
            content: .endurance(EnduranceWorkout(blocks: [.step(step)])))
    }

    private func codes(_ snapshot: WorkoutSnapshot) -> Set<ValidationIssue.Code> {
        Set(snapshot.validate().map(\.code))
    }

    @Test func fixturesAreValid() {
        #expect(Fixture.intervals.validate().isEmpty)
        #expect(Fixture.strength.validate().isEmpty)
        #expect(Fixture.bodyPump.validate().isEmpty)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity])
    func rejectsNonFiniteValues(value: Double) {
        let id = Fixture.id(1)
        for goal in [StepGoal.time(seconds: value), .distance(meters: value)] {
            let issues = run(WorkoutStep(id: id, phase: .active, goal: goal)).validate()
            #expect(issues == [ValidationIssue(.nonFiniteValue, at: id)])
        }
        let pace = run(
            WorkoutStep(
                id: id, phase: .active, goal: .open,
                target: .pace(fastestSecondsPerKilometer: value, slowestSecondsPerKilometer: 300)))
        #expect(pace.validate() == [ValidationIssue(.nonFiniteValue, at: id)])
        #expect(
            codes(
                WorkoutSnapshot(
                    title: "x", activity: .custom, customActivityName: "Yoga",
                    content: .general(GeneralWorkout(plannedDurationSeconds: value))))
                == [.nonFiniteValue])
    }

    @Test(arguments: [0.0, -1.0])
    func durationsDistancesAndPacesMustBePositive(value: Double) {
        #expect(
            codes(run(WorkoutStep(phase: .active, goal: .time(seconds: value)))) == [.notPositive])
        #expect(
            codes(run(WorkoutStep(phase: .active, goal: .distance(meters: value)))) == [
                .notPositive
            ])
        #expect(
            codes(
                run(
                    WorkoutStep(
                        phase: .active, goal: .open,
                        target: .pace(
                            fastestSecondsPerKilometer: value, slowestSecondsPerKilometer: 300))))
                == [.notPositive])
    }

    /// `nil` is "no planned duration", which is valid. Zero is not.
    @Test func zeroDurationIsNotUnknownDuration() {
        func custom(_ seconds: Double?) -> WorkoutSnapshot {
            WorkoutSnapshot(
                title: "Archery", activity: .custom, customActivityName: "Archery",
                content: .general(GeneralWorkout(plannedDurationSeconds: seconds)))
        }
        #expect(custom(nil).validate().isEmpty)
        #expect(codes(custom(0)) == [.notPositive])
    }

    @Test func rejectsAbsurdValues() {
        #expect(
            codes(run(WorkoutStep(phase: .active, goal: .time(seconds: 86_401)))) == [
                .valueTooLarge
            ])
        #expect(
            codes(run(WorkoutStep(phase: .active, goal: .distance(meters: 2_000_000))))
                == [.valueTooLarge])
    }

    @Test func activityAndContentMustMatch() {
        var snapshot = Fixture.intervals
        snapshot.activity = .strength
        #expect(codes(snapshot).contains(.contentDoesNotMatchActivity))

        snapshot = Fixture.strength
        snapshot.activity = .cycling
        #expect(codes(snapshot) == [.contentDoesNotMatchActivity])

        snapshot = Fixture.bodyPump
        snapshot.activity = .running
        snapshot.customActivityName = nil
        #expect(codes(snapshot) == [.contentDoesNotMatchActivity])

        // A custom activity may be a list of exercises.
        snapshot = Fixture.strength
        snapshot.activity = .custom
        snapshot.customActivityName = "BodyPump"
        #expect(snapshot.validate().isEmpty)
    }

    @Test func paceOnlyForRunningAndPowerOnlyForCycling() {
        let pace = WorkoutStep(
            phase: .active, goal: .open,
            target: .pace(fastestSecondsPerKilometer: 270, slowestSecondsPerKilometer: 290))
        let power = WorkoutStep(
            phase: .active, goal: .open, target: .power(lowWatts: 200, highWatts: 250))
        #expect(run(pace, activity: .running).validate().isEmpty)
        #expect(codes(run(pace, activity: .cycling)) == [.paceRequiresRunning])
        #expect(run(power, activity: .cycling).validate().isEmpty)
        #expect(codes(run(power, activity: .running)) == [.powerRequiresCycling])
    }

    @Test func rangesMustNotBeInverted() {
        let pace = WorkoutStep(
            phase: .active, goal: .open,
            target: .pace(fastestSecondsPerKilometer: 300, slowestSecondsPerKilometer: 270))
        let power = WorkoutStep(
            phase: .active, goal: .open, target: .power(lowWatts: 300, highWatts: 250))
        #expect(codes(run(pace)) == [.invertedRange])
        #expect(codes(run(power, activity: .cycling)) == [.invertedRange])
    }

    @Test(arguments: [0, 6, -1])
    func heartRateZoneMustBeOneToFive(zone: Int) {
        let step = WorkoutStep(phase: .active, goal: .open, target: .heartRateZone(zone))
        #expect(codes(run(step)) == [.heartRateZoneOutOfRange])
    }

    @Test func repeatBlocksAreBounded() {
        func workout(count: Int, steps: Int = 1) -> WorkoutSnapshot {
            WorkoutSnapshot(
                title: "x", activity: .running,
                content: .endurance(
                    EnduranceWorkout(blocks: [
                        .repeated(
                            RepeatBlock(
                                count: count,
                                steps: (0..<steps).map { _ in
                                    WorkoutStep(phase: .active, goal: .open)
                                }))
                    ])))
        }
        #expect(workout(count: 100).validate().isEmpty)
        #expect(codes(workout(count: 0)) == [.repeatCountOutOfRange])
        #expect(codes(workout(count: 101)).contains(.repeatCountOutOfRange))
        #expect(codes(workout(count: Int.max)).contains(.tooManyExpandedSteps))
        #expect(codes(workout(count: 100, steps: 11)) == [.tooManyExpandedSteps])
        #expect(codes(workout(count: 3, steps: 0)) == [.emptyRepeatBlock])
    }

    @Test func identifiersMustBeUnique() {
        let step = WorkoutStep(id: Fixture.id(1), phase: .active, goal: .open)
        let snapshot = WorkoutSnapshot(
            title: "x", activity: .running,
            content: .endurance(
                EnduranceWorkout(blocks: [
                    .step(step), .repeated(RepeatBlock(count: 2, steps: [step])),
                ])))
        #expect(snapshot.validate() == [ValidationIssue(.duplicateIdentifier, at: Fixture.id(1))])
    }

    @Test func strengthExerciseRules() {
        let id = Fixture.id(1)
        func exercise(
            name: String = "Squat", sets: Int = 3, repetitions: Int = 5, weight: Double? = nil,
            rest: Double? = nil
        ) -> Set<ValidationIssue.Code> {
            Set(
                PlannedExercise(
                    id: id, name: name, sets: sets, repetitions: repetitions,
                    weightKilograms: weight, restSeconds: rest
                ).validate().map(\.code))
        }
        #expect(exercise().isEmpty)
        #expect(exercise(name: "  ") == [.emptyExerciseName])
        #expect(exercise(sets: 0) == [.setCountOutOfRange])
        #expect(exercise(repetitions: 0) == [.notPositive])
        #expect(exercise(weight: -5) == [.negative])
        #expect(exercise(weight: .nan) == [.nonFiniteValue])
        #expect(exercise(weight: 0).isEmpty)
        #expect(exercise(rest: 0).isEmpty)
        #expect(exercise(rest: -1) == [.negative])
        #expect(
            codes(
                WorkoutSnapshot(
                    title: "x", activity: .strength, content: .strength(.init(exercises: [])))) == [
                    .emptyWorkout
                ])
    }

    @Test func titleAndCustomNameAreRequired() {
        var snapshot = Fixture.bodyPump
        snapshot.title = " \n"
        snapshot.customActivityName = ""
        #expect(codes(snapshot) == [.emptyTitle, .missingCustomActivityName])
        #expect(throws: ValidationError.self) { try snapshot.validated() }
    }
}
