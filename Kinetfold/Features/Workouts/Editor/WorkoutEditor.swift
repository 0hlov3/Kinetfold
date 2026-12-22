import SwiftData
import SwiftUI

/// Creates or edits a workout template, in a sheet.
///
/// The editor works on a draft: a `WorkoutDraft` value in `@State`. It is a copy of the
/// template's definition, not a reference to the stored model, so nothing the user types
/// reaches the store until Save validates the whole draft and calls the template
/// operation. Cancel just drops the draft.
struct WorkoutEditor: View {
    enum Mode {
        case create
        case edit(WorkoutTemplate)
        /// One scheduled workout, for its day only. The template and the plan stay as
        /// they are.
        case occurrence(ScheduledWorkout)
    }

    private let mode: Mode
    /// The draft as it was when the editor opened, to detect unsaved changes.
    private let original: WorkoutDraft

    @State private var draft: WorkoutDraft
    /// Set by the first Save attempt; from then on, every problem is shown as the user
    /// fixes them.
    @State private var showsAllProblems = false
    @State private var confirmsDiscard = false
    @State private var pendingContentKind: ContentKind?
    @State private var saveError: SaveError?
    @State private var pendingUpdate: PendingTemplateUpdate?
    @State private var exerciseRequest: ExerciseEditRequest?
    @State private var stepRequest: StepEditRequest?
    @FocusState private var focus: EditorFocus?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.today) private var today
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// - Parameters:
    ///   - workout: The starting definition: a starter workout or the template's current
    ///     snapshot.
    init(mode: Mode, workout: WorkoutSnapshot) {
        self.mode = mode
        original = WorkoutDraft(workout)
        _draft = State(initialValue: WorkoutDraft(workout))
    }

    private var isCreating: Bool {
        if case .create = mode { true } else { false }
    }

    private var hasChanges: Bool { draft != original }

    private var inputErrors: [WorkoutDraft.Field: InputProblem] {
        if case .failure(let errors) = draft.makeSnapshot() { errors.fields } else { [:] }
    }

    /// Problems with the workout itself. Shown only after a Save attempt, so a new,
    /// still empty workout does not start with error messages.
    private var issues: [ValidationIssue] {
        guard showsAllProblems, case .success(let snapshot) = draft.makeSnapshot() else {
            return []
        }
        return snapshot.validate()
    }

    var body: some View {
        NavigationStack {
            Form {
                if case .occurrence(let occurrence) = mode { occurrenceNote(occurrence) }
                if !issues.isEmpty { issuesSection }
                detailsSection
                contentSections
                notesSection
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: cancel)
                        .accessibilityIdentifier("cancel-editor")
                        .confirmationDialog(
                            "Discard your changes?", isPresented: $confirmsDiscard,
                            titleVisibility: .visible
                        ) {
                            Button("Discard Changes", role: .destructive) { dismiss() }
                            Button("Keep Editing", role: .cancel) {}
                        }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("save-workout")
                }
            }
            .keyboardDoneButton($focus)
            .interactiveDismissDisabled(hasChanges)
            .sheet(item: $exerciseRequest) { request in
                ExerciseEditor(form: request.form, isNew: request.isNew) { exercise in
                    strengthWorkout.wrappedValue.upsertExercise(exercise)
                }
            }
            .sheet(item: $stepRequest) { request in
                StepEditor(form: request.form, isNew: request.isNew, activity: draft.activity) {
                    step in
                    enduranceWorkout.wrappedValue.upsertStep(step, at: request.location)
                }
            }
            // End text editing before a nested editor opens, so the keyboard does not
            // come back for the name field when it closes.
            .onChange(of: stepRequest?.id) { focus = nil }
            .onChange(of: exerciseRequest?.id) { focus = nil }
            .navigationDestination(for: RepeatBlockRoute.self) { route in
                RepeatBlockEditor(
                    blockID: route.id, workout: enduranceWorkout, activity: draft.activity,
                    problemIDs: problemIDs, stepRequest: $stepRequest)
            }
            .alert(
                "Could Not Save", isPresented: .present($saveError),
                presenting: saveError
            ) { _ in
                Button("OK") {}
            } message: { error in
                Text(WorkoutErrorText.message(for: error.error))
            }
            .templateUpdateChoice($pendingUpdate) { update in
                commit {
                    try update.template.update(to: update.snapshot, now: .now, in: modelContext)
                }
            } withScheduled: { update in
                commit {
                    try update.template.updateAndApplyToFutureOccurrences(
                        update.snapshot, today: today, now: .now, in: modelContext)
                }
            }
            .confirmationDialog(
                "Change the content type?", isPresented: .present($pendingContentKind),
                titleVisibility: .visible, presenting: pendingContentKind
            ) { kind in
                Button("Change and Remove Content", role: .destructive) {
                    draft.switchContent(to: kind)
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text(
                    draft.content.kind == .strength
                        ? "The exercises of this workout will be removed."
                        : "The planned duration of this workout will be removed.")
            }
            .onAppear {
                if isCreating { focus = .title }
            }
        }
    }

    private var title: Text {
        switch mode {
        case .create: Text(draft.activity.newWorkoutTitle)
        case .edit: Text("Edit Workout")
        case .occurrence: Text("Edit for This Day")
        }
    }

    // MARK: Sections

    private func occurrenceNote(_ occurrence: ScheduledWorkout) -> some View {
        Section {
            Label {
                if let day = occurrence.day {
                    Text(
                        "Changes apply only to this workout on \(day.formatted(.dateTime.weekday(.wide).month(.wide).day())). The workout in your library and the plan stay as they are."
                    )
                }
            } icon: {
                Image(systemName: "calendar.badge.exclamationmark")
            }
            .font(.subheadline)
        }
    }

    private var issuesSection: some View {
        Section {
            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                Label {
                    Text(issueMessage(issue))
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                }
            }
        } header: {
            Text("Fix Before Saving")
        }
        .accessibilityIdentifier("validation-issues")
    }

    private var detailsSection: some View {
        Section {
            LabeledContent("Name") {
                TextField("Name", text: $draft.title, prompt: Text("Required"))
                    .multilineTextAlignment(
                        dynamicTypeSize.isAccessibilitySize ? .leading : .trailing
                    )
                    .focused($focus, equals: .title)
                    .submitLabel(.done)
                    .accessibilityIdentifier("workout-name")
            }
            if draft.activity == .custom {
                LabeledContent("Activity") {
                    TextField("Activity", text: $draft.customActivityName, prompt: Text("Required"))
                        .multilineTextAlignment(
                            dynamicTypeSize.isAccessibilitySize ? .leading : .trailing
                        )
                        .focused($focus, equals: .customActivityName)
                        .accessibilityIdentifier("custom-activity-name")
                }
                Picker("Content", selection: contentKindSelection) {
                    Text(ContentKind.general.customTitle).tag(ContentKind.general)
                    Text(ContentKind.strength.customTitle).tag(ContentKind.strength)
                }
            } else {
                LabeledContent("Activity") { Text(draft.activity.title) }
            }
        } footer: {
            if draft.activity == .custom {
                if draft.content.kind == .strength {
                    Text(
                        "For example, a class, a sport, or mobility training. A planned duration is only available for unstructured content."
                    )
                } else {
                    Text("For example, a class, a sport, or mobility training.")
                }
            }
        }
    }

    @ViewBuilder
    private var contentSections: some View {
        switch draft.content {
        case .endurance:
            EnduranceSection(
                workout: enduranceWorkout, activity: draft.activity, problemIDs: problemIDs,
                stepRequest: $stepRequest)
        case .strength:
            StrengthSection(
                workout: strengthWorkout, problemIDs: problemIDs, editing: $exerciseRequest)
        case .general:
            generalSection
        }
    }

    private var generalSection: some View {
        Section {
            Toggle("Planned Duration", isOn: $draft.hasPlannedDuration.animation())
                .accessibilityIdentifier("toggle-planned-duration")
            if draft.hasPlannedDuration {
                DurationField(
                    title: "Duration", value: $draft.plannedDuration,
                    problem: visibleProblem(inputErrors[.plannedDuration]), focus: $focus,
                    tag: "plannedDuration")
            }
        }
    }

    private var notesSection: some View {
        Section("Notes") {
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .lineLimit(3...)
                .focused($focus, equals: .notes)
        }
    }

    // MARK: Helpers

    /// The IDs of the steps, repeat blocks, and exercises that have a problem.
    private var problemIDs: Set<UUID> { Set(issues.compactMap(\.elementID)) }

    /// The draft's strength content. `WorkoutContent.strength` ignores `nil`, so this
    /// binding can only change the exercises, never the kind of content.
    private var strengthWorkout: Binding<StrengthWorkout> {
        Binding {
            draft.content.strength ?? StrengthWorkout(exercises: [])
        } set: {
            draft.content.strength = $0
        }
    }

    private var enduranceWorkout: Binding<EnduranceWorkout> {
        Binding {
            draft.content.endurance ?? EnduranceWorkout(blocks: [])
        } set: {
            draft.content.endurance = $0
        }
    }

    /// The content type of a custom activity. Switching asks first when it would discard
    /// something.
    private var contentKindSelection: Binding<ContentKind> {
        Binding {
            draft.content.kind
        } set: { kind in
            if draft.content.losesInformation(switchingTo: kind)
                || (draft.content.kind == .general && draft.hasPlannedDuration)
            {
                pendingContentKind = kind
            } else {
                draft.switchContent(to: kind)
            }
        }
    }

    /// A missing value is only reported after the first Save attempt; text that is not a
    /// number is reported right away.
    private func visibleProblem(_ problem: InputProblem?) -> InputProblem? {
        guard let problem else { return nil }
        return problem == .missing && !showsAllProblems ? nil : problem
    }

    private func issueMessage(_ issue: ValidationIssue) -> String {
        let message = String(localized: issue.message(contentKind: draft.content.kind))
        guard let id = issue.elementID, let element = elementName(id) else { return message }
        return "\(element): \(message)"
    }

    /// The name of the step or exercise an issue refers to.
    private func elementName(_ id: UUID) -> String? {
        switch draft.content {
        case .endurance(let workout):
            if let step = workout.step(id: id) { return String(localized: step.phase.title) }
            if workout.repeatBlock(id: id) != nil { return String(localized: "Repeat") }
            return nil
        case .strength(let workout):
            guard let exercise = workout.exercise(id: id) else { return nil }
            return exercise.name.isEmpty ? String(localized: "Exercise") : exercise.name
        case .general:
            return nil
        }
    }

    // MARK: Actions

    private func cancel() {
        if hasChanges {
            confirmsDiscard = true
        } else {
            dismiss()
        }
    }

    private func save() {
        focus = nil
        showsAllProblems = true
        guard case .success(let snapshot) = draft.makeSnapshot() else {
            announce("Some values need to be fixed.")
            return
        }
        guard snapshot.validate().isEmpty else {
            announce("The workout has problems that need to be fixed.")
            return
        }
        do {
            switch mode {
            case .create:
                try WorkoutTemplate.create(snapshot, now: .now, in: modelContext)
            case .edit(let template):
                // Scheduled workouts keep their own copy. If future ones use this
                // template, the user chooses whether they get the new version too.
                let impact = template.updateImpact(from: today, afterEditing: true)
                if hasChanges, impact.updated > 0 {
                    pendingUpdate = PendingTemplateUpdate(
                        template: template, snapshot: snapshot, impact: impact)
                    return
                }
                try template.update(to: snapshot, now: .now, in: modelContext)
            case .occurrence(let occurrence):
                // Saving without changes does not mark the workout as changed.
                if hasChanges {
                    try occurrence.customize(snapshot, now: .now, in: modelContext)
                }
            }
            dismiss()
        } catch {
            saveError = SaveError(error: error)
        }
    }

    /// Saves the chosen way and closes the editor, or reports the error.
    private func commit(_ save: () throws -> Void) {
        do {
            try save()
            dismiss()
        } catch {
            saveError = SaveError(error: error)
        }
    }

    private func announce(_ message: LocalizedStringResource) {
        AccessibilityNotification.Announcement(String(localized: message)).post()
    }
}

/// An error from saving, wrapped so an alert can present it.
struct SaveError: Identifiable {
    let id = UUID()
    let error: any Error
}

extension Binding where Value == Bool {
    /// `true` while `item` is set; setting `false` clears it. For presenting alerts and
    /// dialogs from an optional value.
    static func present<Item>(_ item: Binding<Item?>) -> Binding<Bool> {
        Binding {
            item.wrappedValue != nil
        } set: { isPresented in
            if !isPresented { item.wrappedValue = nil }
        }
    }
}

#Preview("New run") {
    WorkoutEditor(mode: .create, workout: .starter(for: .running))
}

// The sample data exists only in Debug builds (SampleWorkouts.swift).
#if DEBUG
    #Preview("Custom activity", traits: .sampleData) {
        WorkoutEditor(mode: .create, workout: SampleWorkouts.bodyPump)
    }
#endif
