import SwiftUI

extension ExerciseForm: Identifiable {}

/// The exercises of a strength workout (or of a custom activity with exercises).
///
/// Tapping an exercise asks the workout editor to open `ExerciseEditor` on a copy (the
/// sheet is presented from the editor, outside the lazily rendered list). Its changes
/// reach the workout draft only when the user taps Done. Exercises are addressed by ID,
/// so the editor updates the right exercise even if the list was reordered meanwhile.
struct StrengthSection: View {
    @Binding var workout: StrengthWorkout
    /// Exercises with validation problems, to mark their rows.
    let problemIDs: Set<UUID>
    @Binding var editing: ExerciseEditRequest?

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            ForEach(workout.exercises) { exercise in
                Button {
                    editing = ExerciseEditRequest(
                        form: ExerciseForm(exercise, locale: locale), isNew: false)
                } label: {
                    ExerciseRow(exercise: exercise)
                        .problemBadge(problemIDs.contains(exercise.id))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Opens the exercise"))
                .rowActions(actions(for: exercise))
            }
            .onMove { workout.exercises.move(fromOffsets: $0, toOffset: $1) }
            .onDelete { workout.exercises.remove(atOffsets: $0) }

            Button {
                editing = ExerciseEditRequest(form: .new(locale: locale), isNew: true)
            } label: {
                Label("Add Exercise", systemImage: "plus.circle.fill")
            }
            .accessibilityIdentifier("add-exercise")
        } header: {
            Text("Exercises")
        } footer: {
            Text("The order is a suggestion. Exercises can be done in any order.")
        }
    }

    private func actions(for exercise: PlannedExercise) -> [RowAction] {
        var actions: [RowAction] = []
        let index = workout.exercises.firstIndex { $0.id == exercise.id } ?? 0
        if index > 0 {
            actions.append(.moveUp { workout.moveExercise(id: exercise.id, by: -1) })
        }
        if index < workout.exercises.count - 1 {
            actions.append(.moveDown { workout.moveExercise(id: exercise.id, by: 1) })
        }
        actions.append(.delete { workout.removeExercise(id: exercise.id) })
        return actions
    }
}

/// A request to open the exercise editor.
struct ExerciseEditRequest: Identifiable {
    let form: ExerciseForm
    let isNew: Bool
    var id: UUID { form.id }
}

/// Edits one exercise, in a sheet. Cancel discards the changes; Done checks the input
/// and hands the exercise back.
struct ExerciseEditor: View {
    private let original: ExerciseForm
    private let isNew: Bool
    private let onDone: (PlannedExercise) -> Void

    @State private var form: ExerciseForm
    @State private var showsAllProblems = false
    @State private var confirmsDiscard = false
    @FocusState private var focus: EditorFocus?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    init(form: ExerciseForm, isNew: Bool, onDone: @escaping (PlannedExercise) -> Void) {
        original = form
        self.isNew = isNew
        self.onDone = onDone
        _form = State(initialValue: form)
    }

    private var result: Result<PlannedExercise, InputErrors<ExerciseForm.Field>> {
        form.makeExercise(locale: locale)
    }

    private func problem(_ field: ExerciseForm.Field) -> InputProblem? {
        guard case .failure(let errors) = result, let problem = errors.fields[field] else {
            return nil
        }
        return problem == .missing && !showsAllProblems ? nil : problem
    }

    private var issues: [ValidationIssue] {
        guard showsAllProblems, case .success(let exercise) = result else { return [] }
        return exercise.validate()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("Name", text: $form.name, prompt: Text("Required"))
                            .multilineTextAlignment(.trailing)
                            .focused($focus, equals: .exerciseName)
                            .accessibilityIdentifier("exercise-name")
                    }
                    Stepper(value: $form.sets, in: WorkoutLimits.setCount) {
                        LabeledContent("Sets") { Text(form.sets, format: .number) }
                    }
                    .accessibilityIdentifier("exercise-sets")
                    Stepper(value: $form.repetitions, in: 1...WorkoutLimits.maximumRepetitions) {
                        LabeledContent("Repetitions") { Text(form.repetitions, format: .number) }
                    }
                    .accessibilityIdentifier("exercise-repetitions")
                }
                Section {
                    Toggle("Weight", isOn: $form.hasWeight.animation())
                        .accessibilityIdentifier("toggle-weight")
                    if form.hasWeight {
                        NumberField(
                            title: "Weight", text: $form.weightKilograms, unit: "kg",
                            problem: problem(.weight), focus: $focus, tag: "weight")
                    }
                }
                Section {
                    Toggle("Rest Between Sets", isOn: $form.hasRest.animation())
                        .accessibilityIdentifier("toggle-rest")
                    if form.hasRest {
                        DurationField(
                            title: "Rest", value: $form.rest, problem: problem(.rest),
                            focus: $focus, tag: "rest")
                    }
                }
                Section("Notes") {
                    TextField("Notes", text: $form.notes, axis: .vertical)
                        .lineLimit(2...)
                        .focused($focus, equals: .notes)
                }
                if !issues.isEmpty {
                    Section("Fix Before Continuing") {
                        ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                            Label {
                                Text(issue.message(contentKind: .strength))
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? Text("New Exercise") : Text("Edit Exercise"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if form != original { confirmsDiscard = true } else { dismiss() }
                    }
                    .accessibilityIdentifier("cancel-exercise")
                    .confirmationDialog(
                        "Discard your changes?", isPresented: $confirmsDiscard,
                        titleVisibility: .visible
                    ) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done", action: done)
                        .accessibilityIdentifier("done-exercise")
                }
            }
            .keyboardDoneButton($focus)
            .interactiveDismissDisabled(form != original)
            .onAppear {
                if isNew { focus = .exerciseName }
            }
        }
    }

    private func done() {
        focus = nil
        showsAllProblems = true
        guard case .success(let exercise) = result, exercise.validate().isEmpty else {
            AccessibilityNotification.Announcement(
                String(localized: "Some values need to be fixed.")
            ).post()
            return
        }
        onDone(exercise)
        dismiss()
    }
}

#Preview("Exercise") {
    ExerciseEditor(form: .new(locale: .current), isNew: true) { _ in }
}
