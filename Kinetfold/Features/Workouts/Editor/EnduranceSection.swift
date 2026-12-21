import SwiftUI

/// Navigates the workout editor to a repeat block, by its ID.
struct RepeatBlockRoute: Hashable {
    let id: UUID
}

/// The steps and repeat blocks of a running or cycling workout.
///
/// Steps open `StepEditor` in a sheet (presented by the workout editor); repeat blocks
/// open `RepeatBlockEditor`. Both address their element by ID in the draft.
struct EnduranceSection: View {
    @Binding var workout: EnduranceWorkout
    let activity: ActivityKind
    let problemIDs: Set<UUID>
    @Binding var stepRequest: StepEditRequest?

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            ForEach(workout.blocks) { block in
                switch block {
                case .step(let step):
                    Button {
                        stepRequest = StepEditRequest(
                            form: StepForm(step, locale: locale), location: .topLevel,
                            isNew: false)
                    } label: {
                        StepRow(step: step)
                            .problemBadge(problemIDs.contains(step.id))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Opens the step"))
                    .rowActions(actions(for: block))
                case .repeated(let repeatBlock):
                    NavigationLink(value: RepeatBlockRoute(id: repeatBlock.id)) {
                        RepeatBlockRow(block: repeatBlock)
                            .problemBadge(
                                problemIDs.contains(repeatBlock.id)
                                    || repeatBlock.steps.contains { problemIDs.contains($0.id) })
                    }
                    .rowActions(actions(for: block))
                }
            }
            .onMove { workout.blocks.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { workout.blocks.remove(atOffsets: $0) }

            AddStepMenu(activity: activity, includesRepeat: true) { phase in
                stepRequest = StepEditRequest(
                    form: StepForm(.makeDefault(phase: phase, for: activity), locale: locale),
                    location: .topLevel, isNew: true)
            } addRepeat: {
                workout.blocks.append(.repeated(.makeDefault(for: activity)))
            }
        } header: {
            Text("Steps")
        }

        Section("Summary") {
            EnduranceSummaryRows(summary: EnduranceSummary(workout))
        }
    }

    private func actions(for block: EnduranceBlock) -> [RowAction] {
        let id = block.id
        var actions: [RowAction] = []
        if workout.canMoveElement(id: id, by: -1) {
            actions.append(.moveUp { workout.moveElement(id: id, by: -1) })
        }
        if workout.canMoveElement(id: id, by: 1) {
            actions.append(.moveDown { workout.moveElement(id: id, by: 1) })
        }
        if workout.canMoveStepIntoPrecedingRepeat(id: id) {
            actions.append(
                RowAction(title: "Move into Repeat Above", systemImage: "arrow.turn.left.up") {
                    workout.moveStepIntoPrecedingRepeat(id: id)
                })
        }
        actions.append(.delete { workout.removeElement(id: id) })
        return actions
    }
}

/// A repeat block in the step list: "Repeat 5 times" and its steps.
private struct RepeatBlockRow: View {
    let block: RepeatBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Repeat \(block.count) times", systemImage: "repeat")
            ForEach(block.steps) { step in
                Text(verbatim: "\(String(localized: step.phase.title)) · \(step.detailText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "Repeat \(block.count) times: \(block.steps.map(\.accessibilityText).joined(separator: "; "))"
            ))
    }
}

/// "Add Step" with a choice of phase and, at the top level, a repeat block.
struct AddStepMenu: View {
    let activity: ActivityKind
    let includesRepeat: Bool
    let addStep: (StepPhase) -> Void
    var addRepeat: () -> Void = {}

    var body: some View {
        Menu {
            ForEach(StepPhase.allCases, id: \.self) { phase in
                Button {
                    addStep(phase)
                } label: {
                    Text(phase.title)
                }
                .accessibilityIdentifier("add-step-\(phase.rawValue)")
            }
            if includesRepeat {
                Divider()
                Button("Repeat Block", systemImage: "repeat", action: addRepeat)
                    .accessibilityIdentifier("add-repeat")
            }
        } label: {
            // The whole row opens the menu, not only the label.
            Label("Add Step", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .accessibilityIdentifier("add-step")
    }
}
