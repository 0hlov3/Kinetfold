import Foundation

// The structure of a workout as plain value types.
//
// These types are stored as versioned JSON (see `PayloadCoding`) inside SwiftData
// models, not as SwiftData entities: arrays keep their order without index fields, a
// workout is copied by assigning it, and the types are tested without a database.
// `docs/architecture.md` explains the trade-off.
//
// Property names are the JSON keys. Renaming a stored property changes the format:
// add `CodingKeys` that keep the old key, or bump the payload's format version.

/// The kind of activity a workout is for.
///
/// The raw values are persisted. They are stable identifiers: add cases, never rename a
/// raw value.
nonisolated enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case running = "running"
    case cycling = "cycling"
    case strength = "strength"
    /// Anything else, named by the user: BodyPump, archery, yoga.
    case custom = "custom"
}

/// A complete, self-contained workout definition.
///
/// A template produces one, a scheduled workout stores one, and a session freezes one
/// when it starts. Because it is a value, copying it can never accidentally share state
/// with the original.
nonisolated struct WorkoutSnapshot: Hashable, Sendable, Codable {
    var title: String
    var activity: ActivityKind
    /// The user's name for a `.custom` activity, such as "BodyPump".
    var customActivityName: String?
    var notes: String
    var content: WorkoutContent

    init(
        title: String, activity: ActivityKind, customActivityName: String? = nil,
        notes: String = "", content: WorkoutContent
    ) {
        self.title = title
        self.activity = activity
        self.customActivityName = customActivityName
        self.notes = notes
        self.content = content
    }
}

/// What a workout consists of. Which case is allowed depends on the activity (see
/// `WorkoutValidation`).
nonisolated enum WorkoutContent: Hashable, Sendable {
    case endurance(EnduranceWorkout)
    case strength(StrengthWorkout)
    case general(GeneralWorkout)
}

// MARK: - Endurance

/// A running or cycling workout: an ordered list of steps and repeat blocks.
nonisolated struct EnduranceWorkout: Hashable, Sendable, Codable {
    var blocks: [EnduranceBlock]
}

/// One element of an endurance workout.
nonisolated enum EnduranceBlock: Hashable, Sendable {
    case step(WorkoutStep)
    /// Steps repeated a number of times. Repeat blocks do not nest.
    case repeated(RepeatBlock)
}

/// A group of steps that runs `count` times.
///
/// Every step runs in every repetition, including the last one: a recovery step at the
/// end of the block also runs after the final interval. To skip it, put the last
/// interval after the block instead.
nonisolated struct RepeatBlock: Hashable, Sendable, Codable, Identifiable {
    var id: UUID
    var count: Int
    var steps: [WorkoutStep]

    init(id: UUID = UUID(), count: Int, steps: [WorkoutStep]) {
        self.id = id
        self.count = count
        self.steps = steps
    }
}

/// A single step of an endurance workout.
nonisolated struct WorkoutStep: Hashable, Sendable, Codable, Identifiable {
    var id: UUID
    var phase: StepPhase
    var goal: StepGoal
    /// `nil` means no intensity target.
    var target: IntensityTarget?
    var notes: String

    init(
        id: UUID = UUID(), phase: StepPhase, goal: StepGoal, target: IntensityTarget? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.phase = phase
        self.goal = goal
        self.target = target
        self.notes = notes
    }
}

/// The role of a step. Raw values are persisted.
nonisolated enum StepPhase: String, Codable, CaseIterable, Sendable {
    case warmUp = "warmUp"
    case active = "active"
    case recovery = "recovery"
    case rest = "rest"
    case coolDown = "coolDown"
}

/// When a step ends.
nonisolated enum StepGoal: Hashable, Sendable {
    case time(seconds: Double)
    case distance(meters: Double)
    /// Ends when the user moves on, for example by pressing the lap button.
    case open
}

/// The intensity to hold during a step.
nonisolated enum IntensityTarget: Hashable, Sendable {
    /// A heart rate zone number, `1...5`. It is resolved against the user's zone profile
    /// for the activity at execution time, so no personal values are stored here.
    case heartRateZone(Int)
    /// Running only. Pace in seconds per kilometer; `fastest` is the smaller number.
    case pace(fastestSecondsPerKilometer: Double, slowestSecondsPerKilometer: Double)
    /// Cycling only. Power in watts.
    case power(lowWatts: Int, highWatts: Int)
}

// MARK: - Strength

/// A strength workout: exercises that can be done in any order.
nonisolated struct StrengthWorkout: Hashable, Sendable, Codable {
    var exercises: [PlannedExercise]
}

/// An exercise as it occurs in one workout.
///
/// There are three identities:
/// - `exerciseDefinitionID`: what the exercise *is* ("bench press"), shared across
///   templates, so progress can be aggregated without comparing names. Optional until an
///   exercise catalog exists.
/// - `id`: this occurrence in this workout. Session logs refer to it.
/// - `ExerciseLog`: what was done for this occurrence in one session.
nonisolated struct PlannedExercise: Hashable, Sendable, Codable, Identifiable {
    var id: UUID
    var exerciseDefinitionID: UUID?
    var name: String
    var sets: Int
    var repetitions: Int
    var weightKilograms: Double?
    /// Rest between sets. `nil` is unspecified; `0` means no rest.
    var restSeconds: Double?
    var notes: String

    init(
        id: UUID = UUID(), exerciseDefinitionID: UUID? = nil, name: String, sets: Int,
        repetitions: Int, weightKilograms: Double? = nil, restSeconds: Double? = nil,
        notes: String = ""
    ) {
        self.id = id
        self.exerciseDefinitionID = exerciseDefinitionID
        self.name = name
        self.sets = sets
        self.repetitions = repetitions
        self.weightKilograms = weightKilograms
        self.restSeconds = restSeconds
        self.notes = notes
    }
}

// MARK: - General

/// A workout without inner structure, such as a BodyPump class or archery practice.
nonisolated struct GeneralWorkout: Hashable, Sendable, Codable {
    /// `nil` means unspecified, which is different from zero (zero is invalid).
    var plannedDurationSeconds: Double?

    init(plannedDurationSeconds: Double? = nil) {
        self.plannedDurationSeconds = plannedDurationSeconds
    }
}
