import Foundation

/// What an endurance workout adds up to, with repeat blocks counted in full.
///
/// A workout mixes steps that end after a time, after a distance, or when the user moves
/// on, so there is not always a single total. The summary keeps the parts apart, and
/// offers a total duration or distance only when every step contributes to it:
/// - `totalDurationSeconds`: only time-based steps.
/// - `totalDistanceMeters`: only distance-based steps.
/// - `estimatedDurationSeconds`: no open steps, and every distance step has a pace
///   target to estimate its time from (the middle of the pace range).
nonisolated struct EnduranceSummary: Hashable, Sendable {
    /// The sum of all time-based steps.
    var timedSeconds: Double = 0
    /// The sum of all distance-based steps.
    var distanceMeters: Double = 0
    /// Executed steps of each kind; a step in a repeat block counts once per repetition.
    var timedStepCount = 0
    var distanceStepCount = 0
    var openStepCount = 0
    /// Estimated time of the distance steps; `nil` if any of them has no pace target.
    private var estimatedDistanceSeconds: Double? = 0

    init(_ workout: EnduranceWorkout) {
        for block in workout.blocks {
            switch block {
            case .step(let step):
                add(step, times: 1)
            case .repeated(let repeatBlock):
                // Every step runs in every repetition, including a recovery after the
                // last one.
                for step in repeatBlock.steps { add(step, times: max(0, repeatBlock.count)) }
            }
        }
    }

    var stepCount: Int { timedStepCount + distanceStepCount + openStepCount }

    /// The planned duration of the whole workout, if every step is time-based.
    var totalDurationSeconds: Double? {
        stepCount > 0 && distanceStepCount == 0 && openStepCount == 0 ? timedSeconds : nil
    }

    /// The planned distance of the whole workout, if every step is distance-based.
    var totalDistanceMeters: Double? {
        stepCount > 0 && timedStepCount == 0 && openStepCount == 0 ? distanceMeters : nil
    }

    /// An estimate of the whole workout's duration, when distance steps make an exact
    /// total impossible but their pace targets allow an estimate. `nil` if the duration is
    /// exact (see `totalDurationSeconds`) or cannot be estimated.
    var estimatedDurationSeconds: Double? {
        guard distanceStepCount > 0, openStepCount == 0, let estimatedDistanceSeconds else {
            return nil
        }
        return timedSeconds + estimatedDistanceSeconds
    }

    private mutating func add(_ step: WorkoutStep, times: Int) {
        guard times > 0 else { return }
        let factor = Double(times)
        switch step.goal {
        case .time(let seconds):
            timedSeconds += seconds * factor
            timedStepCount += times
        case .distance(let meters):
            distanceMeters += meters * factor
            distanceStepCount += times
            if case .pace(let fastest, let slowest) = step.target {
                estimatedDistanceSeconds? += meters / 1000 * (fastest + slowest) / 2 * factor
            } else {
                estimatedDistanceSeconds = nil
            }
        case .open:
            openStepCount += times
        }
    }
}

/// What a strength workout adds up to.
nonisolated struct StrengthSummary: Hashable, Sendable {
    var exerciseCount: Int
    var setCount: Int

    init(_ workout: StrengthWorkout) {
        exerciseCount = workout.exercises.count
        setCount = workout.exercises.reduce(0) { $0 + max(0, $1.sets) }
    }
}
