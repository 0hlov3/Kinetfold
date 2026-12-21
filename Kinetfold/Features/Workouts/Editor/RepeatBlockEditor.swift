import SwiftUI

/// A repeat block of the workout draft: its count and its steps.
///
/// It is pushed onto the workout editor's navigation stack and edits the draft directly;
/// the workout editor's Cancel discards these changes together with all others. The block
/// is looked up by ID on every render, so if it no longer exists the screen says so
/// instead of editing another block.
struct RepeatBlockEditor: View {
    let blockID: UUID
    @Binding var workout: EnduranceWorkout
    let activity: ActivityKind
    let problemIDs: Set<UUID>
    @Binding var stepRequest: StepEditRequest?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if let block = workout.repeatBlock(id: blockID) {
                content(block)
            } else {
                ContentUnavailableView(
                    "Repeat Block Removed", systemImage: "repeat",
                    description: Text("This repeat block is no longer part of the workout."))
            }
        }
        .navigationTitle("Repeat")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ block: RepeatBlock) -> some View {
        Form {
            Section {
                Stepper(value: count(of: block), in: WorkoutLimits.repeatCount) {
                    LabeledContent("Repetitions") { Text(block.count, format: .number) }
                }
                .accessibilityIdentifier("repeat-count")
            } footer: {
                Text(
                    "Every step runs in every repetition, including after the last one. To skip a recovery after the last interval, move that interval out of the block."
                )
            }

            Section("Steps") {
                ForEach(block.steps) { step in
                    Button {
                        stepRequest = StepEditRequest(
                            form: StepForm(step, locale: locale), location: .inRepeat(blockID),
                            isNew: false)
                    } label: {
                        StepRow(step: step)
                            .problemBadge(problemIDs.contains(step.id))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Opens the step"))
                    .rowActions(actions(for: step, in: block))
                }
                .onMove { source, destination in
                    var changed = block
                    changed.steps.move(fromOffsets: source, toOffset: destination)
                    workout.replaceRepeatBlock(changed)
                }
                .onDelete { offsets in
                    var changed = block
                    changed.steps.remove(atOffsets: offsets)
                    workout.replaceRepeatBlock(changed)
                }

                AddStepMenu(activity: activity, includesRepeat: false) { phase in
                    stepRequest = StepEditRequest(
                        form: StepForm(.makeDefault(phase: phase, for: activity), locale: locale),
                        location: .inRepeat(blockID), isNew: true)
                }
            }

            Section {
                Button("Delete Repeat Block", role: .destructive) {
                    dismiss()
                    workout.removeElement(id: blockID)
                }
            }
        }
    }

    private func count(of block: RepeatBlock) -> Binding<Int> {
        Binding {
            block.count
        } set: { count in
            guard var current = workout.repeatBlock(id: blockID) else { return }
            current.count = count
            workout.replaceRepeatBlock(current)
        }
    }

    private func actions(for step: WorkoutStep, in block: RepeatBlock) -> [RowAction] {
        var actions: [RowAction] = []
        if workout.canMoveElement(id: step.id, by: -1) {
            actions.append(.moveUp { workout.moveElement(id: step.id, by: -1) })
        }
        if workout.canMoveElement(id: step.id, by: 1) {
            actions.append(.moveDown { workout.moveElement(id: step.id, by: 1) })
        }
        actions.append(
            RowAction(title: "Move out of Repeat", systemImage: "arrow.turn.down.left") {
                if block.steps.count == 1 { dismiss() }
                workout.moveStepOutOfRepeat(id: step.id)
            })
        actions.append(.delete { workout.removeElement(id: step.id) })
        return actions
    }
}
