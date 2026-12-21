import Foundation

/// What the user actually did in one workout session.
///
/// Strength exercises are logged per `PlannedExercise.id`, never by position, so the
/// exercises can be done in any order. Recorded values are separate from the planned
/// values copied into each set.
///
/// Endurance progress (the current step, per-step times) is not recorded yet: an
/// endurance session stores only summary values. See `docs/architecture.md`.
nonisolated struct SessionLog: Hashable, Sendable, Codable {
    /// One entry per planned exercise, in the order of the workout.
    var exercises: [ExerciseLog]
    /// Total elapsed time. `nil` is unknown, which is different from zero.
    var elapsedSeconds: Double?
    var distanceMeters: Double?
    var notes: String

    /// A fresh log for `content`: one pending entry per exercise, one set per planned set.
    init(for content: WorkoutContent) {
        if case .strength(let workout) = content {
            exercises = workout.exercises.map(ExerciseLog.init(planned:))
        } else {
            exercises = []
        }
        elapsedSeconds = nil
        distanceMeters = nil
        notes = ""
    }
}

nonisolated extension SessionLog: VersionedPayload {
    static let currentFormatVersion = 1
}

/// The state of one exercise in a session. Raw values are persisted.
nonisolated enum ExerciseState: String, Codable, CaseIterable, Sendable {
    /// Not finished yet. It may have logged sets, which makes it "in progress".
    case pending = "pending"
    /// Put aside for now, for example because the equipment is busy. The user is
    /// expected to come back to it.
    case deferred = "deferred"
    case completed = "completed"
    /// Deliberately left out of this session. Unlike `deferred`, the user does not
    /// intend to come back to it.
    case skipped = "skipped"
}

/// The log of one exercise in one session.
nonisolated struct ExerciseLog: Hashable, Sendable, Codable, Identifiable {
    /// The `PlannedExercise.id` in the session's snapshot.
    var plannedExerciseID: UUID
    /// Copied from the plan so analytics can group by exercise without the snapshot.
    var exerciseDefinitionID: UUID?
    var state: ExerciseState
    /// When the exercise was last deferred; orders the "come back to" queue.
    var deferredAt: Date?
    var sets: [SetLog]
    var notes: String

    var id: UUID { plannedExerciseID }

    init(planned: PlannedExercise) {
        plannedExerciseID = planned.id
        exerciseDefinitionID = planned.exerciseDefinitionID
        state = .pending
        deferredAt = nil
        sets = (0..<max(0, planned.sets)).map { _ in
            SetLog(
                plannedRepetitions: planned.repetitions,
                plannedWeightKilograms: planned.weightKilograms)
        }
        notes = ""
    }

    /// Whether at least one set has been logged.
    var hasLoggedSets: Bool { sets.contains { $0.completedAt != nil } }
}

/// One set: what was planned and what was recorded.
nonisolated struct SetLog: Hashable, Sendable, Codable, Identifiable {
    var id: UUID
    /// `nil` for sets added during the session.
    var plannedRepetitions: Int?
    var plannedWeightKilograms: Double?
    /// May be zero: a failed attempt is still a recorded set.
    var actualRepetitions: Int?
    var actualWeightKilograms: Double?
    /// `nil` until the set is done.
    var completedAt: Date?

    init(
        id: UUID = UUID(), plannedRepetitions: Int? = nil, plannedWeightKilograms: Double? = nil
    ) {
        self.id = id
        self.plannedRepetitions = plannedRepetitions
        self.plannedWeightKilograms = plannedWeightKilograms
    }
}

nonisolated enum SessionLogError: Error, Hashable, Sendable {
    enum Action: Hashable, Sendable {
        case `defer`, resume, complete, skip, reopen, logSet
    }

    case unknownExercise(UUID)
    case unknownSet(UUID)
    case invalidTransition(from: ExerciseState, action: Action)
    case invalid([ValidationIssue])
}

// MARK: - State transitions

nonisolated extension SessionLog {
    /// Puts an exercise aside to come back to later.
    mutating func deferExercise(_ id: UUID, at date: Date) throws(SessionLogError) {
        try transition(id, .defer, allowedFrom: [.pending]) {
            $0.state = .deferred
            $0.deferredAt = date
        }
    }

    /// Returns a deferred exercise to the pending ones.
    mutating func resumeExercise(_ id: UUID) throws(SessionLogError) {
        try transition(id, .resume, allowedFrom: [.deferred]) {
            $0.state = .pending
            $0.deferredAt = nil
        }
    }

    /// Marks an exercise as done, whether or not every planned set was logged.
    mutating func completeExercise(_ id: UUID) throws(SessionLogError) {
        try transition(id, .complete, allowedFrom: [.pending, .deferred]) {
            $0.state = .completed
            $0.deferredAt = nil
        }
    }

    /// Leaves an exercise out of this session. Logged sets are kept.
    mutating func skipExercise(_ id: UUID) throws(SessionLogError) {
        try transition(id, .skip, allowedFrom: [.pending, .deferred]) {
            $0.state = .skipped
            $0.deferredAt = nil
        }
    }

    /// Undoes `completeExercise` or `skipExercise`.
    mutating func reopenExercise(_ id: UUID) throws(SessionLogError) {
        try transition(id, .reopen, allowedFrom: [.completed, .skipped]) {
            $0.state = .pending
        }
    }

    /// Records a set as done with the actual values. Logging a set of a deferred exercise
    /// means the user came back to it, so it becomes pending again. Logging an already
    /// logged set corrects it.
    mutating func logSet(
        _ setID: UUID, of exerciseID: UUID, repetitions: Int, weightKilograms: Double?,
        at date: Date
    ) throws(SessionLogError) {
        try Self.validateRecorded(repetitions: repetitions, weightKilograms: weightKilograms)
        try transition(exerciseID, .logSet, allowedFrom: [.pending, .deferred, .completed]) {
            exercise throws(SessionLogError) in
            guard let index = exercise.sets.firstIndex(where: { $0.id == setID }) else {
                throw .unknownSet(setID)
            }
            exercise.sets[index].actualRepetitions = repetitions
            exercise.sets[index].actualWeightKilograms = weightKilograms
            if exercise.sets[index].completedAt == nil { exercise.sets[index].completedAt = date }
            if exercise.state == .deferred {
                exercise.state = .pending
                exercise.deferredAt = nil
            }
        }
    }

    /// Marks a logged set as not done and clears its recorded values.
    mutating func clearSet(_ setID: UUID, of exerciseID: UUID) throws(SessionLogError) {
        try updateExercise(exerciseID) { exercise throws(SessionLogError) in
            guard let index = exercise.sets.firstIndex(where: { $0.id == setID }) else {
                throw .unknownSet(setID)
            }
            exercise.sets[index].actualRepetitions = nil
            exercise.sets[index].actualWeightKilograms = nil
            exercise.sets[index].completedAt = nil
        }
    }

    /// Adds an extra, unplanned set and returns its ID.
    @discardableResult
    mutating func addSet(to exerciseID: UUID) throws(SessionLogError) -> UUID {
        let set = SetLog()
        try updateExercise(exerciseID) { $0.sets.append(set) }
        return set.id
    }

    /// Removes a set, planned or not.
    mutating func removeSet(_ setID: UUID, from exerciseID: UUID) throws(SessionLogError) {
        try updateExercise(exerciseID) { exercise throws(SessionLogError) in
            guard let index = exercise.sets.firstIndex(where: { $0.id == setID }) else {
                throw .unknownSet(setID)
            }
            exercise.sets.remove(at: index)
        }
    }

    /// Records the summary of an endurance or general workout. `nil` means unknown.
    mutating func recordSummary(
        elapsedSeconds: Double?, distanceMeters: Double?
    ) throws(SessionLogError) {
        var issues: [ValidationIssue] = []
        if let elapsedSeconds {
            issues += validateNonNegative(
                elapsedSeconds, maximum: WorkoutLimits.maximumStepSeconds, at: nil)
        }
        if let distanceMeters {
            issues += validateNonNegative(
                distanceMeters, maximum: WorkoutLimits.maximumStepMeters, at: nil)
        }
        guard issues.isEmpty else { throw .invalid(issues) }
        self.elapsedSeconds = elapsedSeconds
        self.distanceMeters = distanceMeters
    }

    func exercise(_ id: UUID) -> ExerciseLog? {
        exercises.first { $0.plannedExerciseID == id }
    }

    /// The exercises in the order to show them during a workout: pending ones in workout
    /// order, then deferred ones in the order they were deferred, then completed and
    /// skipped ones in workout order. The stored order never changes.
    var queue: [ExerciseLog] {
        let indexed = exercises.enumerated()
        func inOrder(_ state: ExerciseState) -> [ExerciseLog] {
            indexed.filter { $0.element.state == state }.map(\.element)
        }
        let deferred = indexed.filter { $0.element.state == .deferred }
            .sorted {
                ($0.element.deferredAt ?? .distantPast, $0.offset)
                    < ($1.element.deferredAt ?? .distantPast, $1.offset)
            }
            .map(\.element)
        return inOrder(.pending) + deferred + inOrder(.completed) + inOrder(.skipped)
    }

    // MARK: Helpers

    private mutating func transition(
        _ id: UUID, _ action: SessionLogError.Action, allowedFrom states: Set<ExerciseState>,
        _ change: (inout ExerciseLog) throws(SessionLogError) -> Void
    ) throws(SessionLogError) {
        try updateExercise(id) { exercise throws(SessionLogError) in
            guard states.contains(exercise.state) else {
                throw .invalidTransition(from: exercise.state, action: action)
            }
            try change(&exercise)
        }
    }

    /// Applies `change` to a copy and stores it only if `change` succeeds, so a failed
    /// operation leaves the log untouched.
    private mutating func updateExercise(
        _ id: UUID, _ change: (inout ExerciseLog) throws(SessionLogError) -> Void
    ) throws(SessionLogError) {
        guard let index = exercises.firstIndex(where: { $0.plannedExerciseID == id }) else {
            throw .unknownExercise(id)
        }
        var exercise = exercises[index]
        try change(&exercise)
        exercises[index] = exercise
    }

    private static func validateRecorded(
        repetitions: Int, weightKilograms: Double?
    ) throws(SessionLogError) {
        var issues: [ValidationIssue] = []
        if repetitions < 0 {
            issues.append(.init(.negative))
        } else if repetitions > WorkoutLimits.maximumRepetitions {
            issues.append(.init(.valueTooLarge))
        }
        if let weightKilograms {
            issues += validateNonNegative(
                weightKilograms, maximum: WorkoutLimits.maximumWeightKilograms, at: nil)
        }
        guard issues.isEmpty else { throw .invalid(issues) }
    }
}
