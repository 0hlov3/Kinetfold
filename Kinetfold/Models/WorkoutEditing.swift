import Foundation

// Editing operations on workout content, used by the editors.
//
// They work on values and address elements by their stable `id`, never by position: an
// editor that holds the ID of a step keeps editing that step after the list around it was
// reordered, and an ID that no longer exists is reported (`false`) instead of silently
// editing a neighbor. Moving an element keeps its ID.

nonisolated extension EnduranceBlock: Identifiable {
    var id: UUID {
        switch self {
        case .step(let step): step.id
        case .repeated(let block): block.id
        }
    }
}

/// Which content case a workout uses, without the content itself.
nonisolated enum ContentKind: String, CaseIterable, Hashable, Sendable {
    case endurance
    case strength
    case general
}

nonisolated extension WorkoutContent {
    var kind: ContentKind {
        switch self {
        case .endurance: .endurance
        case .strength: .strength
        case .general: .general
        }
    }

    /// The endurance workout, if this is one. Setting a value replaces the content;
    /// setting `nil` is ignored, so a binding through this property can never change the
    /// content's kind by accident.
    var endurance: EnduranceWorkout? {
        get { if case .endurance(let workout) = self { workout } else { nil } }
        set { if let newValue { self = .endurance(newValue) } }
    }

    /// The strength workout, if this is one. See `endurance` for the setter.
    var strength: StrengthWorkout? {
        get { if case .strength(let workout) = self { workout } else { nil } }
        set { if let newValue { self = .strength(newValue) } }
    }

    /// The general workout, if this is one. See `endurance` for the setter.
    var general: GeneralWorkout? {
        get { if case .general(let workout) = self { workout } else { nil } }
        set { if let newValue { self = .general(newValue) } }
    }

    /// Empty content of `kind`, for switching a custom activity between unstructured and
    /// exercise-based content.
    static func empty(_ kind: ContentKind) -> WorkoutContent {
        switch kind {
        case .endurance: .endurance(EnduranceWorkout(blocks: []))
        case .strength: .strength(StrengthWorkout(exercises: []))
        case .general: .general(GeneralWorkout())
        }
    }

    /// Whether replacing this content with empty content of `kind` loses something the
    /// user entered, so the editor must ask first.
    func losesInformation(switchingTo kind: ContentKind) -> Bool {
        guard kind != self.kind else { return false }
        switch self {
        case .endurance(let workout): return !workout.blocks.isEmpty
        case .strength(let workout): return !workout.exercises.isEmpty
        case .general(let workout): return workout.plannedDurationSeconds != nil
        }
    }

    /// A copy whose steps, repeat blocks, and exercises have new IDs, for duplicating a
    /// workout. `exerciseDefinitionID` is kept: the copy contains the same exercises.
    func withFreshIdentifiers() -> WorkoutContent {
        switch self {
        case .endurance(let workout):
            return .endurance(
                EnduranceWorkout(
                    blocks: workout.blocks.map { block in
                        switch block {
                        case .step(let step):
                            return .step(step.withFreshIdentifier())
                        case .repeated(let repeatBlock):
                            var copy = repeatBlock
                            copy.id = UUID()
                            copy.steps = repeatBlock.steps.map { $0.withFreshIdentifier() }
                            return .repeated(copy)
                        }
                    }))
        case .strength(let workout):
            return .strength(
                StrengthWorkout(
                    exercises: workout.exercises.map { exercise in
                        var copy = exercise
                        copy.id = UUID()
                        return copy
                    }))
        case .general:
            return self
        }
    }
}

nonisolated extension WorkoutStep {
    fileprivate func withFreshIdentifier() -> WorkoutStep {
        var copy = self
        copy.id = UUID()
        return copy
    }
}

// MARK: - Starter content and defaults

nonisolated extension WorkoutSnapshot {
    /// The content a new workout starts with, so that a simple workout needs nothing
    /// but a name: a 30-minute run or a 60-minute ride in zone 2, a 60-minute custom
    /// activity. A strength workout starts empty, because there is no sensible default
    /// exercise.
    static func starter(for activity: ActivityKind) -> WorkoutSnapshot {
        let content: WorkoutContent
        switch activity {
        case .running:
            content = .endurance(
                EnduranceWorkout(blocks: [
                    .step(
                        WorkoutStep(
                            phase: .active, goal: .time(seconds: 30 * 60),
                            target: .heartRateZone(2)))
                ]))
        case .cycling:
            content = .endurance(
                EnduranceWorkout(blocks: [
                    .step(
                        WorkoutStep(
                            phase: .active, goal: .time(seconds: 60 * 60),
                            target: .heartRateZone(2)))
                ]))
        case .strength:
            content = .strength(StrengthWorkout(exercises: []))
        case .custom:
            content = .general(GeneralWorkout(plannedDurationSeconds: 60 * 60))
        }
        return WorkoutSnapshot(
            title: "", activity: activity, customActivityName: activity == .custom ? "" : nil,
            content: content)
    }
}

nonisolated extension WorkoutStep {
    /// A new step with typical values for its phase.
    static func makeDefault(phase: StepPhase, for activity: ActivityKind) -> WorkoutStep {
        switch phase {
        case .warmUp:
            WorkoutStep(phase: phase, goal: .time(seconds: 10 * 60), target: .heartRateZone(1))
        case .active:
            if activity == .running {
                WorkoutStep(phase: phase, goal: .distance(meters: 1000))
            } else {
                WorkoutStep(phase: phase, goal: .time(seconds: 5 * 60))
            }
        case .recovery:
            WorkoutStep(phase: phase, goal: .time(seconds: 2 * 60), target: .heartRateZone(1))
        case .rest:
            WorkoutStep(phase: phase, goal: .time(seconds: 60))
        case .coolDown:
            WorkoutStep(phase: phase, goal: .time(seconds: 10 * 60), target: .heartRateZone(1))
        }
    }
}

nonisolated extension RepeatBlock {
    /// A new repeat block: 4 × (active step, 2 min recovery).
    static func makeDefault(for activity: ActivityKind) -> RepeatBlock {
        RepeatBlock(
            count: 4,
            steps: [
                .makeDefault(phase: .active, for: activity),
                .makeDefault(phase: .recovery, for: activity),
            ])
    }
}

// MARK: - Endurance editing

/// Where a step of an endurance workout is.
nonisolated enum StepLocation: Hashable, Sendable {
    /// Directly in the workout's block list.
    case topLevel
    /// Inside the repeat block with this ID.
    case inRepeat(UUID)
}

nonisolated extension EnduranceWorkout {
    /// The step with `id`, at the top level or inside a repeat block.
    func step(id: UUID) -> WorkoutStep? {
        for block in blocks {
            switch block {
            case .step(let step) where step.id == id:
                return step
            case .repeated(let repeatBlock):
                if let step = repeatBlock.steps.first(where: { $0.id == id }) { return step }
            default:
                continue
            }
        }
        return nil
    }

    func repeatBlock(id: UUID) -> RepeatBlock? {
        for case .repeated(let block) in blocks where block.id == id { return block }
        return nil
    }

    func location(ofStep id: UUID) -> StepLocation? {
        for block in blocks {
            switch block {
            case .step(let step) where step.id == id:
                return .topLevel
            case .repeated(let repeatBlock) where repeatBlock.steps.contains { $0.id == id }:
                return .inRepeat(repeatBlock.id)
            default:
                continue
            }
        }
        return nil
    }

    /// Replaces the step that has `step.id`, wherever it is. Returns `false`, changing
    /// nothing, if there is no such step.
    @discardableResult
    mutating func replaceStep(_ step: WorkoutStep) -> Bool {
        for index in blocks.indices {
            switch blocks[index] {
            case .step(let existing) where existing.id == step.id:
                blocks[index] = .step(step)
                return true
            case .repeated(var repeatBlock):
                if let stepIndex = repeatBlock.steps.firstIndex(where: { $0.id == step.id }) {
                    repeatBlock.steps[stepIndex] = step
                    blocks[index] = .repeated(repeatBlock)
                    return true
                }
            default:
                continue
            }
        }
        return false
    }

    /// Replaces the repeat block that has `block.id`. Returns `false`, changing nothing,
    /// if there is no such block.
    @discardableResult
    mutating func replaceRepeatBlock(_ block: RepeatBlock) -> Bool {
        guard
            let index = blocks.firstIndex(where: {
                if case .repeated(let existing) = $0 { existing.id == block.id } else { false }
            })
        else { return false }
        blocks[index] = .repeated(block)
        return true
    }

    /// Replaces the step if it exists, otherwise appends it at `location`. Returns
    /// `false` if the location is a repeat block that does not exist.
    @discardableResult
    mutating func upsertStep(_ step: WorkoutStep, at location: StepLocation) -> Bool {
        if replaceStep(step) { return true }
        switch location {
        case .topLevel:
            blocks.append(.step(step))
            return true
        case .inRepeat(let blockID):
            guard var repeatBlock = repeatBlock(id: blockID) else { return false }
            repeatBlock.steps.append(step)
            return replaceRepeatBlock(repeatBlock)
        }
    }

    /// Removes a top-level step or repeat block, or a step inside a repeat block.
    @discardableResult
    mutating func removeElement(id: UUID) -> Bool {
        if let index = blocks.firstIndex(where: { $0.id == id }) {
            blocks.remove(at: index)
            return true
        }
        guard case .inRepeat(let blockID) = location(ofStep: id),
            var repeatBlock = repeatBlock(id: blockID)
        else { return false }
        repeatBlock.steps.removeAll { $0.id == id }
        return replaceRepeatBlock(repeatBlock)
    }

    /// Moves a top-level element, or a step within its repeat block, by `offset`
    /// positions (negative moves up). Returns `false` if the move is not possible.
    @discardableResult
    mutating func moveElement(id: UUID, by offset: Int) -> Bool {
        if blocks.contains(where: { $0.id == id }) {
            return blocks.moveElement(withID: id, by: offset)
        }
        guard case .inRepeat(let blockID) = location(ofStep: id),
            var repeatBlock = repeatBlock(id: blockID),
            repeatBlock.steps.moveElement(withID: id, by: offset)
        else { return false }
        return replaceRepeatBlock(repeatBlock)
    }

    /// Moves a top-level step to the end of the repeat block directly above it.
    @discardableResult
    mutating func moveStepIntoPrecedingRepeat(id: UUID) -> Bool {
        guard let index = blocks.firstIndex(where: { $0.id == id }), index > 0,
            case .step(let step) = blocks[index],
            case .repeated(var repeatBlock) = blocks[index - 1]
        else { return false }
        repeatBlock.steps.append(step)
        blocks[index - 1] = .repeated(repeatBlock)
        blocks.remove(at: index)
        return true
    }

    /// Moves a step out of its repeat block to the top level: above the block if it is
    /// the block's first step, below it otherwise. A block left without steps is removed.
    @discardableResult
    mutating func moveStepOutOfRepeat(id: UUID) -> Bool {
        guard case .inRepeat(let blockID) = location(ofStep: id),
            let blockIndex = blocks.firstIndex(where: { $0.id == blockID }),
            case .repeated(var repeatBlock) = blocks[blockIndex],
            let stepIndex = repeatBlock.steps.firstIndex(where: { $0.id == id })
        else { return false }
        let step = repeatBlock.steps.remove(at: stepIndex)
        let isFirst = stepIndex == 0
        if repeatBlock.steps.isEmpty {
            blocks[blockIndex] = .step(step)
        } else {
            blocks[blockIndex] = .repeated(repeatBlock)
            blocks.insert(.step(step), at: isFirst ? blockIndex : blockIndex + 1)
        }
        return true
    }

    func canMoveElement(id: UUID, by offset: Int) -> Bool {
        var copy = self
        return copy.moveElement(id: id, by: offset)
    }

    func canMoveStepIntoPrecedingRepeat(id: UUID) -> Bool {
        var copy = self
        return copy.moveStepIntoPrecedingRepeat(id: id)
    }
}

// MARK: - Strength editing

nonisolated extension StrengthWorkout {
    func exercise(id: UUID) -> PlannedExercise? {
        exercises.first { $0.id == id }
    }

    /// Replaces the exercise that has `exercise.id`, or appends it if there is none.
    mutating func upsertExercise(_ exercise: PlannedExercise) {
        if let index = exercises.firstIndex(where: { $0.id == exercise.id }) {
            exercises[index] = exercise
        } else {
            exercises.append(exercise)
        }
    }

    @discardableResult
    mutating func removeExercise(id: UUID) -> Bool {
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return false }
        exercises.remove(at: index)
        return true
    }

    @discardableResult
    mutating func moveExercise(id: UUID, by offset: Int) -> Bool {
        exercises.moveElement(withID: id, by: offset)
    }
}

nonisolated extension Array where Element: Identifiable {
    /// Moves the element with `id` by `offset` positions. Returns `false`, changing
    /// nothing, if there is no such element or the target position is out of range.
    @discardableResult
    mutating func moveElement(withID id: Element.ID, by offset: Int) -> Bool {
        guard offset != 0, let index = firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        guard indices.contains(target) else { return false }
        let element = remove(at: index)
        insert(element, at: target)
        return true
    }
}
