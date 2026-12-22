import SwiftData
import SwiftUI

/// Chooses a workout from the library, as a pushed list.
///
/// Archived workouts are only listed when `keeping` already uses one, so an existing
/// plan slot can keep it; a new choice is always an active workout. Workouts that this
/// version cannot read are listed but cannot be chosen.
struct WorkoutPicker: View {
    @Binding var selection: UUID?
    /// The workout the edited item uses now, which stays available even if it is
    /// archived or cannot be read.
    var keeping: UUID?

    @Query private var templates: [WorkoutTemplate]
    @Environment(\.locale) private var locale

    var body: some View {
        Picker("Workout", selection: $selection) {
            Text("Choose a Workout").tag(UUID?.none)
                .selectionDisabled()
            ForEach(choices) { template in
                let isReadable = (try? template.snapshot()) != nil
                WorkoutPickerOption(template: template, isReadable: isReadable)
                    .tag(Optional(template.id))
                    .selectionDisabled(!isReadable && template.id != keeping)
            }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier("workout-picker")
    }

    private var choices: [WorkoutTemplate] {
        templates
            .filter { !$0.isArchived || $0.id == keeping }
            .sorted {
                LibrarySortKey.areInIncreasingOrder(
                    $0.librarySortKey, $1.librarySortKey, locale: locale)
            }
    }
}

private struct WorkoutPickerOption: View {
    let template: WorkoutTemplate
    let isReadable: Bool

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: template.name)
                if !isReadable {
                    Text("Can’t read this workout")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                } else if template.isArchived {
                    Text("Archived")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: template.activity?.systemImage ?? "questionmark.circle")
                .foregroundStyle(template.activity?.color ?? .secondary)
        }
    }
}
