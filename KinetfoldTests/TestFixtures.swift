import Foundation

@testable import Kinetfold

/// Deterministic values shared by the tests.
enum Fixture {
    /// A fixed UUID, `00000000-0000-0000-0000-00000000000n`, so expected JSON and
    /// identities are stable.
    static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }

    static let berlin = TimeZone(identifier: "Europe/Berlin")!
    static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
    static let auckland = TimeZone(identifier: "Pacific/Auckland")!

    static func date(_ year: Int, _ month: Int, _ day: Int) -> LocalDate {
        LocalDate(year: year, month: month, day: day)!
    }

    /// An instant given as wall-clock time in `timeZone`.
    static func instant(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0,
        in timeZone: TimeZone = berlin
    ) -> Date {
        Calendar.gregorian(in: timeZone).date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// 10 min warm-up, 5 × (1000 m in zone 4, 2 min recovery), 10 min cooldown.
    static let intervals = WorkoutSnapshot(
        title: "Intervals", activity: .running,
        content: .endurance(
            EnduranceWorkout(blocks: [
                .step(WorkoutStep(id: id(1), phase: .warmUp, goal: .time(seconds: 600))),
                .repeated(
                    RepeatBlock(
                        id: id(2), count: 5,
                        steps: [
                            WorkoutStep(
                                id: id(3), phase: .active, goal: .distance(meters: 1000),
                                target: .heartRateZone(4)),
                            WorkoutStep(id: id(4), phase: .recovery, goal: .time(seconds: 120)),
                        ])),
                .step(WorkoutStep(id: id(5), phase: .coolDown, goal: .time(seconds: 600))),
            ])))

    static let benchPressDefinition = id(100)

    static let strength = WorkoutSnapshot(
        title: "Upper Body", activity: .strength,
        content: .strength(
            StrengthWorkout(exercises: [
                PlannedExercise(
                    id: id(11), exerciseDefinitionID: benchPressDefinition, name: "Bench Press",
                    sets: 3, repetitions: 8, weightKilograms: 60, restSeconds: 90),
                PlannedExercise(id: id(12), name: "Pull-up", sets: 3, repetitions: 6),
                PlannedExercise(
                    id: id(13), name: "Overhead Press", sets: 2, repetitions: 10,
                    weightKilograms: 30),
            ])))

    static let bodyPump = WorkoutSnapshot(
        title: "Thursday Class", activity: .custom, customActivityName: "BodyPump",
        content: .general(GeneralWorkout(plannedDurationSeconds: 3600)))
}
