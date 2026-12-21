import Foundation

/// Identifies one executed step of an expanded endurance workout.
///
/// A step inside a repeat block runs several times with the same `WorkoutStep.id`, so the
/// step ID alone is ambiguous. Together with the 1-based repetition number it is unique.
/// A step outside a repeat block has repetition 1.
nonisolated struct ExpandedStepID: Hashable, Sendable, Codable {
    var stepID: UUID
    var repetition: Int
}

/// A step as it is executed, in order, with repeat blocks unrolled.
nonisolated struct ExpandedStep: Hashable, Sendable, Identifiable {
    var id: ExpandedStepID
    var step: WorkoutStep
    /// The repeat block the step belongs to, if any.
    var repeatBlockID: UUID?
    /// How many repetitions the block has, for display such as "Interval 3 of 5".
    var repetitionCount: Int
}

nonisolated enum ExpansionError: Error, Hashable, Sendable {
    case repeatCountOutOfRange(UUID)
    case tooManySteps(Int)
}

nonisolated extension EnduranceWorkout {
    /// The number of steps after unrolling repeat blocks. Computed without allocating, and
    /// saturating instead of overflowing for absurd repeat counts.
    var expandedStepCount: Int {
        blocks.reduce(0) { total, block in
            switch block {
            case .step:
                return total.addingReportingOverflow(1).overflow ? .max : total + 1
            case .repeated(let repeatBlock):
                let product = max(0, repeatBlock.count).multipliedReportingOverflow(
                    by: repeatBlock.steps.count)
                let sum = total.addingReportingOverflow(product.partialValue)
                return product.overflow || sum.overflow ? .max : sum.partialValue
            }
        }
    }

    /// The steps in execution order, with repeat blocks unrolled.
    ///
    /// For 10 min warm-up, 5 × (1000 m, 2 min recovery), 10 min cooldown, this returns
    /// 12 steps; the recovery also runs after the fifth interval.
    func expanded() throws(ExpansionError) -> [ExpandedStep] {
        let count = expandedStepCount
        guard count <= WorkoutLimits.maximumExpandedSteps else { throw .tooManySteps(count) }

        var result: [ExpandedStep] = []
        result.reserveCapacity(count)
        for block in blocks {
            switch block {
            case .step(let step):
                result.append(
                    ExpandedStep(
                        id: ExpandedStepID(stepID: step.id, repetition: 1), step: step,
                        repeatBlockID: nil, repetitionCount: 1))
            case .repeated(let repeatBlock):
                guard WorkoutLimits.repeatCount.contains(repeatBlock.count) else {
                    throw .repeatCountOutOfRange(repeatBlock.id)
                }
                for repetition in 1...repeatBlock.count {
                    for step in repeatBlock.steps {
                        result.append(
                            ExpandedStep(
                                id: ExpandedStepID(stepID: step.id, repetition: repetition),
                                step: step, repeatBlockID: repeatBlock.id,
                                repetitionCount: repeatBlock.count))
                    }
                }
            }
        }
        return result
    }
}
