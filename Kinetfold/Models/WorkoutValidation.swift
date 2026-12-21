import Foundation

/// A problem that makes a workout invalid.
///
/// `elementID` points at the step, repeat block, or exercise with the problem, so an
/// editor can highlight it; it is `nil` for problems with the workout as a whole.
nonisolated struct ValidationIssue: Hashable, Sendable {
    enum Code: Hashable, Sendable {
        case emptyTitle
        case missingCustomActivityName
        /// The content case does not fit the activity, e.g. exercises for a run.
        case contentDoesNotMatchActivity
        case emptyWorkout
        case emptyRepeatBlock
        case repeatCountOutOfRange
        case tooManyExpandedSteps
        /// NaN or infinity.
        case nonFiniteValue
        /// A value that must be greater than zero is zero or negative.
        case notPositive
        /// A value that may be zero is negative.
        case negative
        case valueTooLarge
        case heartRateZoneOutOfRange
        /// A range whose lower bound is above its upper bound.
        case invertedRange
        case paceRequiresRunning
        case powerRequiresCycling
        case emptyExerciseName
        case setCountOutOfRange
        case duplicateIdentifier
    }

    var code: Code
    var elementID: UUID?

    init(_ code: Code, at elementID: UUID? = nil) {
        self.code = code
        self.elementID = elementID
    }
}

/// Thrown when an operation is given an invalid workout or plan.
nonisolated struct ValidationError: Error, Hashable, Sendable {
    var issues: [ValidationIssue]
}

/// Limits that keep data sane and bound the work an expanded workout can cause.
nonisolated enum WorkoutLimits {
    static let repeatCount = 1...100
    static let maximumExpandedSteps = 1000
    static let heartRateZones = 1...5
    /// 24 hours: no single step is longer.
    static let maximumStepSeconds = 86_400.0
    /// 1000 km.
    static let maximumStepMeters = 1_000_000.0
    static let maximumWatts = 3000
    static let setCount = 1...50
    static let maximumRepetitions = 1000
    static let maximumWeightKilograms = 1000.0
}

nonisolated extension WorkoutSnapshot {
    /// All problems with this workout; empty if it is valid.
    func validate() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(.emptyTitle))
        }
        if activity == .custom,
            (customActivityName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            issues.append(.init(.missingCustomActivityName))
        }
        if !Self.allows(content, for: activity) {
            issues.append(.init(.contentDoesNotMatchActivity))
        }
        issues += content.validate(for: activity)
        return issues
    }

    /// Throws a `ValidationError` listing every problem.
    func validated() throws(ValidationError) -> WorkoutSnapshot {
        let issues = validate()
        guard issues.isEmpty else { throw ValidationError(issues: issues) }
        return self
    }

    /// Which content fits which activity.
    ///
    /// Running and cycling are structured endurance workouts, strength training is a list
    /// of exercises. Custom activities are either unstructured or a list of exercises (a
    /// BodyPump class can be described as one).
    static func allows(_ content: WorkoutContent, for activity: ActivityKind) -> Bool {
        switch (activity, content) {
        case (.running, .endurance), (.cycling, .endurance): true
        case (.strength, .strength): true
        case (.custom, .general), (.custom, .strength): true
        default: false
        }
    }
}

nonisolated extension WorkoutContent {
    func validate(for activity: ActivityKind) -> [ValidationIssue] {
        switch self {
        case .endurance(let workout): workout.validate(for: activity)
        case .strength(let workout): workout.validate()
        case .general(let workout): workout.validate()
        }
    }
}

nonisolated extension EnduranceWorkout {
    func validate(for activity: ActivityKind) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if blocks.isEmpty { issues.append(.init(.emptyWorkout)) }

        var seenIDs = Set<UUID>()
        func checkUnique(_ id: UUID) {
            if !seenIDs.insert(id).inserted { issues.append(.init(.duplicateIdentifier, at: id)) }
        }

        for block in blocks {
            switch block {
            case .step(let step):
                checkUnique(step.id)
                issues += step.validate(for: activity)
            case .repeated(let repeatBlock):
                checkUnique(repeatBlock.id)
                if !WorkoutLimits.repeatCount.contains(repeatBlock.count) {
                    issues.append(.init(.repeatCountOutOfRange, at: repeatBlock.id))
                }
                if repeatBlock.steps.isEmpty {
                    issues.append(.init(.emptyRepeatBlock, at: repeatBlock.id))
                }
                for step in repeatBlock.steps {
                    checkUnique(step.id)
                    issues += step.validate(for: activity)
                }
            }
        }
        if expandedStepCount > WorkoutLimits.maximumExpandedSteps {
            issues.append(.init(.tooManyExpandedSteps))
        }
        return issues
    }
}

nonisolated extension WorkoutStep {
    func validate(for activity: ActivityKind) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        func check(_ value: Double, maximum: Double) {
            if !value.isFinite {
                issues.append(.init(.nonFiniteValue, at: id))
            } else if value <= 0 {
                issues.append(.init(.notPositive, at: id))
            } else if value > maximum {
                issues.append(.init(.valueTooLarge, at: id))
            }
        }

        switch goal {
        case .time(let seconds): check(seconds, maximum: WorkoutLimits.maximumStepSeconds)
        case .distance(let meters): check(meters, maximum: WorkoutLimits.maximumStepMeters)
        case .open: break
        }

        switch target {
        case nil:
            break
        case .heartRateZone(let zone):
            if !WorkoutLimits.heartRateZones.contains(zone) {
                issues.append(.init(.heartRateZoneOutOfRange, at: id))
            }
        case .pace(let fastest, let slowest):
            if activity != .running { issues.append(.init(.paceRequiresRunning, at: id)) }
            check(fastest, maximum: WorkoutLimits.maximumStepSeconds)
            check(slowest, maximum: WorkoutLimits.maximumStepSeconds)
            if fastest.isFinite, slowest.isFinite, fastest > slowest {
                issues.append(.init(.invertedRange, at: id))
            }
        case .power(let low, let high):
            if activity != .cycling { issues.append(.init(.powerRequiresCycling, at: id)) }
            if low <= 0 || high <= 0 { issues.append(.init(.notPositive, at: id)) }
            if low > WorkoutLimits.maximumWatts || high > WorkoutLimits.maximumWatts {
                issues.append(.init(.valueTooLarge, at: id))
            }
            if low > high { issues.append(.init(.invertedRange, at: id)) }
        }
        return issues
    }
}

nonisolated extension StrengthWorkout {
    func validate() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if exercises.isEmpty { issues.append(.init(.emptyWorkout)) }
        var seenIDs = Set<UUID>()
        for exercise in exercises {
            if !seenIDs.insert(exercise.id).inserted {
                issues.append(.init(.duplicateIdentifier, at: exercise.id))
            }
            issues += exercise.validate()
        }
        return issues
    }
}

nonisolated extension PlannedExercise {
    func validate() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.init(.emptyExerciseName, at: id))
        }
        if !WorkoutLimits.setCount.contains(sets) {
            issues.append(.init(.setCountOutOfRange, at: id))
        }
        // Planned repetitions must be positive; only *recorded* repetitions may be zero.
        if repetitions <= 0 {
            issues.append(.init(.notPositive, at: id))
        } else if repetitions > WorkoutLimits.maximumRepetitions {
            issues.append(.init(.valueTooLarge, at: id))
        }
        if let weightKilograms {
            issues += validateNonNegative(
                weightKilograms, maximum: WorkoutLimits.maximumWeightKilograms, at: id)
        }
        if let restSeconds {
            issues += validateNonNegative(
                restSeconds, maximum: WorkoutLimits.maximumStepSeconds, at: id)
        }
        return issues
    }
}

nonisolated extension GeneralWorkout {
    func validate() -> [ValidationIssue] {
        guard let plannedDurationSeconds else { return [] }
        if !plannedDurationSeconds.isFinite { return [.init(.nonFiniteValue)] }
        if plannedDurationSeconds <= 0 { return [.init(.notPositive)] }
        if plannedDurationSeconds > WorkoutLimits.maximumStepSeconds {
            return [.init(.valueTooLarge)]
        }
        return []
    }
}

/// Checks a value that may be zero but not negative, infinite, or absurdly large.
nonisolated func validateNonNegative(
    _ value: Double, maximum: Double, at id: UUID?
) -> [ValidationIssue] {
    if !value.isFinite { return [.init(.nonFiniteValue, at: id)] }
    if value < 0 { return [.init(.negative, at: id)] }
    if value > maximum { return [.init(.valueTooLarge, at: id)] }
    return []
}
