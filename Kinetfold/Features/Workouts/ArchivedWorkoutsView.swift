import SwiftData
import SwiftUI

/// Archived templates: hidden from the library, still used by the plans that reference
/// them. They can be restored or deleted.
struct ArchivedWorkoutsView: View {
    @Query(filter: #Predicate<WorkoutTemplate> { $0.isArchived })
    private var templates: [WorkoutTemplate]

    @State private var templateToDelete: WorkoutTemplate?
    @State private var notice: WorkoutActionNotice?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    private var sorted: [WorkoutTemplate] {
        templates.sorted {
            LibrarySortKey.areInIncreasingOrder(
                $0.librarySortKey, $1.librarySortKey, locale: locale)
        }
    }

    var body: some View {
        Group {
            if templates.isEmpty {
                ContentUnavailableView(
                    "No Archived Workouts", systemImage: "archivebox",
                    description: Text("Workouts you archive appear here."))
            } else {
                List {
                    Section {
                        ForEach(sorted) { template in
                            NavigationLink(value: WorkoutRoute.detail(template.id)) {
                                WorkoutRow(template: template)
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Restore", systemImage: "arrow.uturn.backward") {
                                    restore(template)
                                }
                                .tint(.blue)
                            }
                            .contextMenu {
                                Button("Restore", systemImage: "arrow.uturn.backward") {
                                    restore(template)
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    templateToDelete = template
                                }
                            }
                        }
                    } footer: {
                        Text("Archived workouts stay available to the plans that use them.")
                    }
                }
            }
        }
        .navigationTitle("Archived")
        .deleteWorkoutConfirmation($templateToDelete)
        .workoutNoticeAlert($notice)
    }

    private func restore(_ template: WorkoutTemplate) {
        performWorkoutAction($notice) { try template.restore(now: .now, in: modelContext) }
    }
}
