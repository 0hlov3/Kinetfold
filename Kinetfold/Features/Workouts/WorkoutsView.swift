import SwiftData
import SwiftUI

/// Where the Workouts tab can navigate to.
enum WorkoutRoute: Hashable {
    /// A template, by its stable ID. The detail screen looks it up, so a deleted
    /// template shows a placeholder instead of crashing.
    case detail(UUID)
    case archived
}

/// The workout library: active templates, with search, an activity filter, and the
/// entry points for creating workouts.
struct WorkoutsView: View {
    /// Every template, kept up to date by SwiftData. `@Query` is a live query: when the
    /// store changes, the view is rendered again with the new results.
    @Query private var templates: [WorkoutTemplate]

    @State private var path: [WorkoutRoute] = []
    @State private var filter = LibraryFilter()
    @State private var newWorkout: ActivityKind?
    @State private var templateToDelete: WorkoutTemplate?
    @State private var notice: WorkoutActionNotice?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale

    private var activeTemplates: [WorkoutTemplate] {
        templates
            .filter {
                !$0.isArchived
                    && filter.matches(name: $0.name, activityRaw: $0.activityRaw, locale: locale)
            }
            .sorted {
                LibrarySortKey.areInIncreasingOrder(
                    $0.librarySortKey, $1.librarySortKey, locale: locale)
            }
    }

    private var archivedCount: Int { templates.count { $0.isArchived } }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationTitle("Workouts")
                .navigationDestination(for: WorkoutRoute.self) { route in
                    switch route {
                    case .detail(let id): WorkoutDetailView(templateID: id)
                    case .archived: ArchivedWorkoutsView()
                    }
                }
                .searchable(text: $filter.searchText, prompt: Text("Search Workouts"))
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { filterMenu }
                    ToolbarItem(placement: .topBarTrailing) { newWorkoutMenu }
                }
        }
        .sheet(item: $newWorkout) { activity in
            WorkoutEditor(mode: .create, workout: .starter(for: activity))
        }
        .deleteWorkoutConfirmation($templateToDelete)
        .workoutNoticeAlert($notice)
    }

    @ViewBuilder
    private var content: some View {
        let active = activeTemplates
        if active.isEmpty && !filter.isActive {
            emptyLibrary
        } else {
            List {
                if active.isEmpty {
                    noResults
                }
                ForEach(active) { template in
                    NavigationLink(value: WorkoutRoute.detail(template.id)) {
                        WorkoutRow(template: template)
                    }
                    .swipeActions(edge: .leading) {
                        Button("Duplicate", systemImage: "plus.square.on.square") {
                            duplicate(template)
                        }
                        .tint(.blue)
                    }
                    .swipeActions(edge: .trailing) {
                        Button("Archive", systemImage: "archivebox") { archive(template) }
                            .tint(.orange)
                    }
                    .contextMenu { contextMenu(for: template) }
                }
                if archivedCount > 0 && !filter.isActive {
                    Section {
                        NavigationLink(value: WorkoutRoute.archived) {
                            LabeledContent {
                                Text(archivedCount, format: .number)
                            } label: {
                                Label("Archived", systemImage: "archivebox")
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("No Workouts", systemImage: "figure.run")
        } description: {
            Text(
                "Create reusable workouts for running, cycling, strength training, and other activities."
            )
        } actions: {
            newWorkoutMenu
                .menuStyle(.button)
                .buttonStyle(.borderedProminent)
            if archivedCount > 0 {
                Button("Show Archived") { path.append(.archived) }
            }
        }
    }

    @ViewBuilder
    private var noResults: some View {
        let search = filter.searchText.trimmingCharacters(in: .whitespaces)
        if !search.isEmpty {
            ContentUnavailableView.search(text: search)
                .listRowBackground(Color.clear)
        } else {
            ContentUnavailableView {
                Label("No Matching Workouts", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("No workouts match the selected activity.")
            } actions: {
                Button("Show All Workouts") { filter.activity = nil }
            }
            .listRowBackground(Color.clear)
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Activity", selection: $filter.activity) {
                Text("All Activities").tag(ActivityKind?.none)
                ForEach(ActivityKind.allCases) { activity in
                    Label {
                        Text(activity.title)
                    } icon: {
                        Image(systemName: activity.systemImage)
                    }
                    .tag(Optional(activity))
                }
            }
        } label: {
            Label(
                "Filter",
                systemImage: filter.activity == nil
                    ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"
            )
        }
        .accessibilityValue(
            filter.activity.map { Text($0.title) } ?? Text("All Activities")
        )
        .accessibilityIdentifier("activity-filter")
    }

    private var newWorkoutMenu: some View {
        Menu {
            ForEach(ActivityKind.allCases) { activity in
                Button {
                    newWorkout = activity
                } label: {
                    Label {
                        Text(activity.title)
                    } icon: {
                        Image(systemName: activity.systemImage)
                    }
                }
                .accessibilityIdentifier("new-\(activity.rawValue)")
            }
        } label: {
            Label("New Workout", systemImage: "plus")
        }
        .accessibilityIdentifier("new-workout")
    }

    @ViewBuilder
    private func contextMenu(for template: WorkoutTemplate) -> some View {
        Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(template) }
            .disabled((try? template.snapshot()) == nil)
        Button("Archive", systemImage: "archivebox") { archive(template) }
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) {
            templateToDelete = template
        }
    }

    // MARK: Actions

    private func duplicate(_ template: WorkoutTemplate) {
        performWorkoutAction($notice) {
            try template.duplicate(title: template.copyTitle, now: .now, in: modelContext)
        }
    }

    private func archive(_ template: WorkoutTemplate) {
        performWorkoutAction($notice) { try template.archive(now: .now, in: modelContext) }
    }
}

// The sample data exists only in Debug builds (SampleWorkouts.swift).
#if DEBUG
    #Preview("Library", traits: .sampleData) {
        WorkoutsView()
    }
#endif

#Preview("Empty") {
    WorkoutsView()
        .modelContainer(try! KinetfoldStore.makeContainer(at: .inMemory))
}
