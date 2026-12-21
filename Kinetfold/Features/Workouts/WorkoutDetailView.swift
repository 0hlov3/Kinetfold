import SwiftData
import SwiftUI

/// A workout template, read-only, with the actions that apply to it.
struct WorkoutDetailView: View {
    /// A query for the one template with the ID. If the template is deleted, the result
    /// becomes empty and the view shows a placeholder, instead of touching a deleted
    /// model object.
    @Query private var matches: [WorkoutTemplate]

    init(templateID: UUID) {
        _matches = Query(filter: #Predicate<WorkoutTemplate> { $0.id == templateID })
    }

    var body: some View {
        if let template = matches.first {
            WorkoutDetailContent(template: template)
        } else {
            ContentUnavailableView(
                "Workout Not Found", systemImage: "questionmark.folder",
                description: Text("This workout was deleted."))
        }
    }
}

private struct WorkoutDetailContent: View {
    let template: WorkoutTemplate

    @State private var editing: EditRequest?
    @State private var templateToDelete: WorkoutTemplate?
    @State private var notice: WorkoutActionNotice?
    @State private var confirmsApplying = false

    @Environment(\.modelContext) private var modelContext
    @Environment(\.today) private var today
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let result = Result { try template.snapshot() }
        List {
            switch result {
            case .success(let snapshot):
                WorkoutContentList(snapshot: snapshot)
            case .failure(let error):
                unreadable(error)
            }
        }
        .navigationTitle(Text(verbatim: template.name))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editing = (try? result.get()).map(EditRequest.init) }
                    .disabled((try? result.get()) == nil)
                    .accessibilityIdentifier("edit-workout")
            }
            ToolbarItem(placement: .topBarTrailing) {
                actionsMenu(canDuplicate: (try? result.get()) != nil)
            }
        }
        .sheet(item: $editing) { request in
            WorkoutEditor(mode: .edit(template), workout: request.snapshot)
        }
        .confirmationDialog(
            "Update Scheduled Workouts?", isPresented: $confirmsApplying,
            titleVisibility: .visible
        ) {
            let impact = template.updateImpact(from: today, afterEditing: false)
            Button("Update \(impact.updated) Scheduled Workouts") {
                performWorkoutAction($notice) {
                    try template.applyToFutureOccurrences(from: today, now: .now, in: modelContext)
                }
            }
            .accessibilityIdentifier("confirm-apply-template")
        } message: {
            Text(verbatim: template.updateImpact(from: today, afterEditing: false).explanation)
        }
        .deleteWorkoutConfirmation($templateToDelete) { dismiss() }
        .workoutNoticeAlert($notice)
    }

    private func unreadable(_ error: any Error) -> some View {
        Section {
            ContentUnavailableView {
                Label("Can’t Read This Workout", systemImage: "exclamationmark.triangle")
            } description: {
                Text(WorkoutErrorText.message(for: error))
            }
        }
    }

    private func actionsMenu(canDuplicate: Bool) -> some View {
        Menu {
            Button("Duplicate", systemImage: "plus.square.on.square") {
                performWorkoutAction($notice) {
                    try template.duplicate(title: template.copyTitle, now: .now, in: modelContext)
                }
            }
            .disabled(!canDuplicate)
            // After "Update Template Only", future scheduled workouts still have the
            // previous version; this brings it to them later.
            if template.updateImpact(from: today, afterEditing: false).updated > 0 {
                Button("Update Scheduled Workouts…", systemImage: "arrow.triangle.2.circlepath") {
                    confirmsApplying = true
                }
                .accessibilityIdentifier("apply-template")
            }
            if template.isArchived {
                Button("Restore", systemImage: "arrow.uturn.backward") {
                    performWorkoutAction($notice) {
                        try template.restore(now: .now, in: modelContext)
                    }
                }
            } else {
                Button("Archive", systemImage: "archivebox") {
                    performWorkoutAction($notice) {
                        try template.archive(now: .now, in: modelContext)
                    }
                }
            }
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                templateToDelete = template
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("workout-actions")
    }
}

/// A request to edit a workout, for presenting the editor with `sheet(item:)`.
private struct EditRequest: Identifiable {
    let id = UUID()
    let snapshot: WorkoutSnapshot
}

/// The sections that show a workout's definition.
struct WorkoutContentList: View {
    let snapshot: WorkoutSnapshot

    var body: some View {
        Section {
            LabeledContent("Activity", value: snapshot.activityName)
            summaryRows
        }
        switch snapshot.content {
        case .endurance(let workout):
            Section("Steps") {
                ForEach(workout.blocks) { block in
                    EnduranceBlockRow(block: block)
                }
            }
        case .strength(let workout):
            Section {
                ForEach(workout.exercises) { exercise in
                    ExerciseRow(exercise: exercise)
                }
            } header: {
                Text("Exercises")
            } footer: {
                Text("The order is a suggestion. Exercises can be done in any order.")
            }
        case .general:
            EmptyView()
        }
        if !snapshot.notes.isEmpty {
            Section("Notes") {
                Text(verbatim: snapshot.notes)
            }
        }
    }

    @ViewBuilder
    private var summaryRows: some View {
        switch snapshot.content {
        case .endurance(let workout):
            EnduranceSummaryRows(summary: EnduranceSummary(workout))
        case .strength(let workout):
            let summary = StrengthSummary(workout)
            LabeledContent("Exercises") { Text(summary.exerciseCount, format: .number) }
            LabeledContent("Sets") { Text(summary.setCount, format: .number) }
        case .general(let workout):
            LabeledContent("Planned Duration") {
                if let seconds = workout.plannedDurationSeconds {
                    Text(verbatim: WorkoutFormat.duration(seconds))
                } else {
                    Text("Not set")
                }
            }
        }
    }
}

/// The parts of an endurance workout's summary. A total is labeled as such only when
/// it covers every step; otherwise the parts and an estimate are shown separately.
struct EnduranceSummaryRows: View {
    let summary: EnduranceSummary

    var body: some View {
        if let total = summary.totalDurationSeconds {
            LabeledContent("Planned Duration") { Text(verbatim: WorkoutFormat.duration(total)) }
        } else if summary.timedStepCount > 0 {
            LabeledContent("Time-Based Steps") {
                Text(verbatim: WorkoutFormat.duration(summary.timedSeconds))
            }
        }
        if let total = summary.totalDistanceMeters {
            LabeledContent("Planned Distance") { Text(verbatim: WorkoutFormat.distance(total)) }
        } else if summary.distanceStepCount > 0 {
            LabeledContent("Distance-Based Steps") {
                Text(verbatim: WorkoutFormat.distance(summary.distanceMeters))
            }
        }
        if summary.openStepCount > 0 {
            LabeledContent("Open Steps") { Text(summary.openStepCount, format: .number) }
        }
        if let estimate = summary.estimatedDurationSeconds {
            LabeledContent("Estimated Duration") {
                Text("about \(WorkoutFormat.duration(estimate))")
            }
        }
        LabeledContent("Steps") { Text(summary.stepCount, format: .number) }
            .accessibilityHint(Text("Counting every repetition"))
    }
}

/// A step, or a repeat block with its steps.
struct EnduranceBlockRow: View {
    let block: EnduranceBlock

    var body: some View {
        switch block {
        case .step(let step):
            StepRow(step: step)
        case .repeated(let repeatBlock):
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text("Repeat \(repeatBlock.count) times")
                        .font(.headline)
                } icon: {
                    Image(systemName: "repeat")
                }
                ForEach(repeatBlock.steps) { step in
                    StepRow(step: step)
                        .padding(.leading)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct StepRow: View {
    let step: WorkoutStep

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(step.phase.title)
            Text(verbatim: step.detailText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !step.notes.isEmpty {
                Text(verbatim: step.notes)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: step.accessibilityText))
    }
}

struct ExerciseRow: View {
    let exercise: PlannedExercise

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(
                verbatim: exercise.name.isEmpty
                    ? String(localized: "Unnamed Exercise") : exercise.name)
            Text(verbatim: exercise.detailText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !exercise.notes.isEmpty {
                Text(verbatim: exercise.notes)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: exercise.accessibilityText))
    }
}

// The sample data exists only in Debug builds (SampleWorkouts.swift).
#if DEBUG
    #Preview(traits: .sampleData) {
        @Previewable @Query var templates: [WorkoutTemplate]
        NavigationStack {
            if let template = templates.first(where: { $0.name.contains("Intervals") }) {
                WorkoutDetailView(templateID: template.id)
            }
        }
    }
#endif
