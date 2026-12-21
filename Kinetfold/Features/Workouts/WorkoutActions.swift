import SwiftData
import SwiftUI

// Library actions shared by the list, the archive, and the detail screen.

extension WorkoutTemplate {
    /// The name of a duplicate: "Intervals Copy" / "Intervals (Kopie)".
    var copyTitle: String { String(localized: "\(name) Copy") }
}

/// The outcome of an action that the user should be told about.
enum WorkoutActionNotice: Identifiable {
    /// `remove` archived the workout because a plan still uses it.
    case archivedInsteadOfDeleted
    case failed(any Error)

    var id: String {
        switch self {
        case .archivedInsteadOfDeleted: "archived"
        case .failed(let error): "failed-\(error)"
        }
    }
}

/// Asks before deleting a workout, deletes it (or archives it, if a plan still uses
/// it), and reports the outcome.
private struct DeleteWorkoutModifier: ViewModifier {
    @Binding var template: WorkoutTemplate?
    var onDeleted: () -> Void

    @State private var notice: WorkoutActionNotice?
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                deletionTitle, isPresented: .present($template), titleVisibility: .visible,
                presenting: template
            ) { template in
                Button("Delete Workout", role: .destructive) { delete(template) }
                Button("Cancel", role: .cancel) {}
            } message: { template in
                if (try? template.snapshot()) == nil {
                    Text(
                        "This workout cannot be read by this version of Kinetfold. Deleting it removes it permanently."
                    )
                } else {
                    Text(
                        "Scheduled workouts and your history keep their own copy. If a plan still uses this workout, it is archived instead."
                    )
                }
            }
            .workoutNoticeAlert($notice)
    }

    private var deletionTitle: Text {
        Text("Delete “\(template?.name ?? "")”?")
    }

    private func delete(_ template: WorkoutTemplate) {
        do {
            let today = LocalDate(.now, in: .current)
            switch try template.remove(today: today, now: .now, in: modelContext) {
            case .archived: notice = .archivedInsteadOfDeleted
            case .deleted: onDeleted()
            }
        } catch {
            notice = .failed(error)
        }
    }
}

extension View {
    /// Presents the deletion flow while `template` is set.
    func deleteWorkoutConfirmation(
        _ template: Binding<WorkoutTemplate?>, onDeleted: @escaping () -> Void = {}
    ) -> some View {
        modifier(DeleteWorkoutModifier(template: template, onDeleted: onDeleted))
    }

    /// Shows a notice about an action's outcome.
    func workoutNoticeAlert(_ notice: Binding<WorkoutActionNotice?>) -> some View {
        alert(
            Text(notice.wrappedValue?.title ?? "Action Failed"), isPresented: .present(notice),
            presenting: notice.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { notice in
            Text(notice.message)
        }
    }
}

extension WorkoutActionNotice {
    fileprivate var title: LocalizedStringResource {
        switch self {
        case .archivedInsteadOfDeleted: "Workout Archived"
        case .failed: "Action Failed"
        }
    }

    fileprivate var message: LocalizedStringResource {
        switch self {
        case .archivedInsteadOfDeleted:
            "A training plan or a scheduled workout still uses it, so it was archived instead of deleted. You can find it under Archived."
        case .failed(let error):
            WorkoutErrorText.message(for: error)
        }
    }
}

/// Runs a template operation and turns a failure into a notice.
@discardableResult
func performWorkoutAction(
    _ notice: Binding<WorkoutActionNotice?>, _ action: () throws -> Void
) -> Bool {
    do {
        try action()
        return true
    } catch {
        notice.wrappedValue = .failed(error)
        return false
    }
}
