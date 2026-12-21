#if DEBUG
    import Foundation
    import SwiftData
    import SwiftUI

    /// Realistic workouts for previews and UI tests. Debug builds only.
    ///
    /// They are only ever inserted into in-memory stores: previews create their own, and
    /// UI tests ask for them with a launch argument that has no effect on the app's real
    /// store (`shouldSeed`). The app never creates workouts for the user.
    enum SampleWorkouts {
        /// The launch argument that fills the in-memory store of a UI test.
        nonisolated static let launchArgument = "-KinetfoldSampleData"

        /// Whether the app should insert the samples at launch: only into an in-memory
        /// store, and only when asked to.
        nonisolated static func shouldSeed(location: StoreLocation, arguments: [String]) -> Bool {
            location == .inMemory && arguments.contains(launchArgument)
        }

        /// Together with `launchArgument`, also adds `insertSchedule`'s plan.
        nonisolated static let scheduleArgument = "-KinetfoldSampleSchedule"

        nonisolated static func shouldSeedSchedule(arguments: [String]) -> Bool {
            arguments.contains(scheduleArgument)
        }

        nonisolated static let zone2Run = WorkoutSnapshot(
            title: "Zone 2 Run", activity: .running,
            notes: "Easy, conversational pace.",
            content: .endurance(
                EnduranceWorkout(blocks: [
                    .step(
                        WorkoutStep(
                            phase: .active, goal: .time(seconds: 30 * 60),
                            target: .heartRateZone(2)))
                ])))

        nonisolated static let intervals = WorkoutSnapshot(
            title: "5 × 1000 m Intervals", activity: .running,
            content: .endurance(
                EnduranceWorkout(blocks: [
                    .step(
                        WorkoutStep(
                            phase: .warmUp, goal: .time(seconds: 15 * 60),
                            target: .heartRateZone(1))),
                    .repeated(
                        RepeatBlock(
                            count: 5,
                            steps: [
                                WorkoutStep(
                                    phase: .active, goal: .distance(meters: 1000),
                                    target: .pace(
                                        fastestSecondsPerKilometer: 230,
                                        slowestSecondsPerKilometer: 240)),
                                WorkoutStep(
                                    phase: .recovery, goal: .time(seconds: 2 * 60),
                                    target: .heartRateZone(1)),
                            ])),
                    .step(WorkoutStep(phase: .coolDown, goal: .open, notes: "Jog until relaxed.")),
                ])))

        nonisolated static let enduranceRide = WorkoutSnapshot(
            title: "Endurance Ride", activity: .cycling,
            content: .endurance(
                EnduranceWorkout(blocks: [
                    .step(
                        WorkoutStep(
                            phase: .warmUp, goal: .time(seconds: 10 * 60),
                            target: .power(lowWatts: 120, highWatts: 150))),
                    .step(
                        WorkoutStep(
                            phase: .active, goal: .time(seconds: 40 * 60),
                            target: .power(lowWatts: 170, highWatts: 200))),
                    .step(
                        WorkoutStep(
                            phase: .coolDown, goal: .time(seconds: 10 * 60),
                            target: .heartRateZone(1))),
                ])))

        nonisolated static let fullBody = WorkoutSnapshot(
            title: "Full Body", activity: .strength,
            notes: "Any order; skip what is busy and come back to it.",
            content: .strength(
                StrengthWorkout(exercises: [
                    PlannedExercise(
                        name: "Back Squat", sets: 4, repetitions: 8, weightKilograms: 80,
                        restSeconds: 120),
                    PlannedExercise(
                        name: "Bench Press", sets: 4, repetitions: 8, weightKilograms: 62.5,
                        restSeconds: 120),
                    PlannedExercise(
                        name: "Bent-Over Row", sets: 3, repetitions: 10, weightKilograms: 50,
                        restSeconds: 90),
                    PlannedExercise(
                        name: "Dumbbell Lunge", sets: 3, repetitions: 12, weightKilograms: 12.5,
                        restSeconds: 60, notes: "Reps per leg."),
                    PlannedExercise(name: "Plank", sets: 3, repetitions: 1, notes: "Hold 45 s."),
                ])))

        nonisolated static let bodyPump = WorkoutSnapshot(
            title: "Thursday BodyPump", activity: .custom, customActivityName: "BodyPump",
            notes: "Studio 2, bring a towel.",
            content: .general(GeneralWorkout(plannedDurationSeconds: 55 * 60)))

        nonisolated static let archery = WorkoutSnapshot(
            title: "Archery Practice", activity: .custom, customActivityName: "Archery",
            content: .general(GeneralWorkout(plannedDurationSeconds: 90 * 60)))

        nonisolated static let all = [
            zone2Run, intervals, enduranceRide, fullBody, bodyPump, archery,
        ]

        /// Inserts every sample as a template.
        static func insert(into context: ModelContext, now: Date = .now) throws {
            for workout in all {
                try WorkoutTemplate.create(workout, now: now, in: context)
            }
        }

        /// A four-week plan, "Base Block", starting on the Monday of `today`'s week:
        ///
        /// - Monday: Zone 2 Run at 07:00, then Full Body at 18:30
        /// - Tuesday: rest day
        /// - Wednesday: nothing
        /// - Thursday: 5 × 1000 m Intervals at 18:00
        /// - Saturday: Endurance Ride
        ///
        /// If today has workouts, the first one is completed, so screens show more than
        /// one status. Call it after `insert`.
        static func insertSchedule(into context: ModelContext, today: LocalDate, now: Date) throws {
            let templates = Dictionary(
                try context.fetch(FetchDescriptor<WorkoutTemplate>()).map { ($0.name, $0.id) },
                uniquingKeysWith: { first, _ in first })
            func workout(_ name: String, _ weekday: ISOWeekday, _ hour: Int?, _ minute: Int = 0)
                -> PlanDraft.Slot
            {
                .workout(
                    templates[name]!, on: weekday,
                    at: hour.flatMap { LocalTime(hour: $0, minute: minute) })
            }
            let monday = today.adding(days: 1 - today.weekday.rawValue) ?? today
            let draft = PlanDraft(
                name: "Base Block", startDay: monday,
                endDay: monday.adding(days: 27) ?? monday, weekStart: .monday,
                slots: [
                    workout(zone2Run.title, .monday, 7),
                    workout(fullBody.title, .monday, 18, 30),
                    .rest(on: .tuesday),
                    workout(intervals.title, .thursday, 18),
                    workout(enduranceRide.title, .saturday, nil),
                ])
            try TrainingPlan.save(draft, to: nil, today: monday, now: now, in: context)

            let key = today.dayKey
            let todays = try context.fetch(
                FetchDescriptor<ScheduledWorkout>(predicate: #Predicate { $0.dayKey == key })
            ).filter { $0.kind == .workout }.sorted { $0.dayOrderKey < $1.dayOrderKey }
            if let first = todays.first,
                case .started(let session) = try WorkoutSession.start(
                    first, at: now, in: .autoupdatingCurrent, context: context)
            {
                try session.finish(at: now, in: context)
            }
        }

        /// A new in-memory container with the samples.
        static func makeContainer() throws -> ModelContainer {
            let container = try KinetfoldStore.makeContainer(at: .inMemory)
            try insert(into: container.mainContext)
            return container
        }
    }

    /// Gives a preview an in-memory store filled with `SampleWorkouts`.
    ///
    /// A `PreviewModifier` creates its context once and shares it between the previews
    /// that use it: `#Preview(traits: .sampleData) { … }`.
    struct SampleData: PreviewModifier {
        static func makeSharedContext() throws -> ModelContainer {
            try SampleWorkouts.makeContainer()
        }

        func body(content: Content, context: ModelContainer) -> some View {
            content.modelContainer(context)
        }
    }

    extension PreviewTrait where T == Preview.ViewTraits {
        static var sampleData: Self { .modifier(SampleData()) }
    }
#endif
