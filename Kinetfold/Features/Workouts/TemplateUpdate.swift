import SwiftUI

// Bringing a changed workout to the scheduled workouts that use it. Editing a workout
// in the library changes only the library's copy; each scheduled workout has its own.
// The user decides whether future scheduled workouts get the new version, and sees
// first which ones would and which keep theirs.

extension TemplateUpdateImpact {
    /// What updating the scheduled workouts does, one sentence per group, for the
    /// confirmation dialog.
    var explanation: String {
        var lines: [String] = []
        if updated > 0 {
            lines.append(
                String(
                    localized: "\(updated) scheduled workouts from today on get the new version."))
        }
        if keptCustomized > 0 {
            lines.append(
                String(localized: "\(keptCustomized) changed for their day keep their own version.")
            )
        }
        if keptStarted > 0 {
            lines.append(
                String(
                    localized:
                        "\(keptStarted) already started keep the version they were done with."))
        }
        if keptSkipped > 0 {
            lines.append(String(localized: "\(keptSkipped) skipped keep their version."))
        }
        if unreadable > 0 {
            lines.append(String(localized: "\(unreadable) can’t be read and are left as they are."))
        }
        lines.append(String(localized: "Past days and recorded workouts never change."))
        return lines.joined(separator: "\n")
    }
}

/// A saved edit waiting for the user's choice.
struct PendingTemplateUpdate: Identifiable {
    let id = UUID()
    let template: WorkoutTemplate
    let snapshot: WorkoutSnapshot
    let impact: TemplateUpdateImpact
}

extension View {
    /// Asks whether a template edit should also reach its future scheduled workouts.
    /// Cancelling returns to the editor without saving.
    func templateUpdateChoice(
        _ pending: Binding<PendingTemplateUpdate?>,
        templateOnly: @escaping (PendingTemplateUpdate) -> Void,
        withScheduled: @escaping (PendingTemplateUpdate) -> Void
    ) -> some View {
        confirmationDialog(
            "Update Scheduled Workouts Too?", isPresented: .present(pending),
            titleVisibility: .visible, presenting: pending.wrappedValue
        ) { update in
            Button("Update Template and \(update.impact.updated) Scheduled Workouts") {
                withScheduled(update)
            }
            .accessibilityIdentifier("update-template-and-scheduled")
            Button("Update Template Only") { templateOnly(update) }
                .accessibilityIdentifier("update-template-only")
            Button("Keep Editing", role: .cancel) {}
        } message: { update in
            Text(verbatim: update.impact.explanation)
        }
    }
}
