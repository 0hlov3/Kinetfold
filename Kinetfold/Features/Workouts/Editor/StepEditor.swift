import SwiftUI

/// A request to open the step editor: the step's form and where a new step goes.
struct StepEditRequest: Identifiable {
    let form: StepForm
    let location: StepLocation
    let isNew: Bool
    var id: UUID { form.id }
}

/// Edits one step of a running or cycling workout, in a sheet.
///
/// It works on a `StepForm` copy. The input of every goal and target kind is kept while
/// the user switches between them; only the selected kinds are read when they tap Done.
struct StepEditor: View {
    private let original: StepForm
    private let isNew: Bool
    private let activity: ActivityKind
    private let onDone: (WorkoutStep) -> Void

    @State private var form: StepForm
    @State private var showsAllProblems = false
    @State private var confirmsDiscard = false
    @FocusState private var focus: EditorFocus?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        form: StepForm, isNew: Bool, activity: ActivityKind,
        onDone: @escaping (WorkoutStep) -> Void
    ) {
        original = form
        self.isNew = isNew
        self.activity = activity
        self.onDone = onDone
        _form = State(initialValue: form)
    }

    private var result: Result<WorkoutStep, InputErrors<StepForm.Field>> {
        form.makeStep(locale: locale)
    }

    private func problem(_ field: StepForm.Field) -> InputProblem? {
        guard case .failure(let errors) = result, let problem = errors.fields[field] else {
            return nil
        }
        return problem == .missing && !showsAllProblems ? nil : problem
    }

    private var issues: [ValidationIssue] {
        guard showsAllProblems, case .success(let step) = result else { return [] }
        return step.validate(for: activity)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Phase", selection: $form.phase) {
                        ForEach(StepPhase.allCases, id: \.self) { phase in
                            Text(phase.title).tag(phase)
                        }
                    }
                    .accessibilityIdentifier("step-phase")
                }
                goalSection
                targetSection
                Section("Notes") {
                    TextField("Notes", text: $form.notes, axis: .vertical)
                        .lineLimit(2...)
                        .focused($focus, equals: .notes)
                }
                if !issues.isEmpty {
                    Section("Fix Before Continuing") {
                        ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                            Label {
                                Text(issue.message(contentKind: .endurance))
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? Text("New Step") : Text("Edit Step"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if form != original { confirmsDiscard = true } else { dismiss() }
                    }
                    .accessibilityIdentifier("cancel-step")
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
                        .accessibilityIdentifier("done-step")
                }
            }
            .keyboardDoneButton($focus)
            .interactiveDismissDisabled(form != original)
        }
    }

    // MARK: Sections

    private var goalSection: some View {
        Section {
            choicePicker(
                "Ends After", selection: $form.goalKind, options: StepForm.GoalKind.allCases
            ) {
                Text($0.title)
            }
            .accessibilityIdentifier("step-goal")
            switch form.goalKind {
            case .time:
                DurationField(
                    title: "Duration", value: $form.duration, problem: problem(.duration),
                    focus: $focus, tag: "duration")
            case .distance:
                NumberField(
                    title: "Distance", text: $form.distanceKilometers, unit: "km",
                    problem: problem(.distance), focus: $focus, tag: "distance")
            case .open:
                Text("The step ends when you move on, for example with the lap button.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Goal")
        }
    }

    private var targetSection: some View {
        Section {
            Picker("Target", selection: $form.targetKind) {
                ForEach(StepForm.targetKinds(for: activity), id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .accessibilityIdentifier("step-target")
            switch form.targetKind {
            case .none:
                EmptyView()
            case .heartRateZone:
                Picker("Zone", selection: $form.heartRateZone) {
                    ForEach(Array(WorkoutLimits.heartRateZones), id: \.self) { zone in
                        Text("Zone \(zone)").tag(zone)
                    }
                }
                .accessibilityIdentifier("step-zone")
            case .pace:
                DurationField(
                    title: "Fastest", value: $form.fastestPace, unitSuffix: "/km",
                    problem: problem(.fastestPace), focus: $focus, tag: "fastestPace")
                DurationField(
                    title: "Slowest", value: $form.slowestPace, unitSuffix: "/km",
                    problem: problem(.slowestPace), focus: $focus, tag: "slowestPace")
            case .power:
                NumberField(
                    title: "From", text: $form.lowWatts, unit: "W", keyboard: .numberPad,
                    problem: problem(.lowWatts), focus: $focus, tag: "lowWatts")
                NumberField(
                    title: "To", text: $form.highWatts, unit: "W", keyboard: .numberPad,
                    problem: problem(.highWatts), focus: $focus, tag: "highWatts")
            }
        } header: {
            Text("Target")
        } footer: {
            if form.targetKind == .heartRateZone {
                Text("Zone 1 is the easiest, zone 5 the hardest.")
            }
        }
    }

    /// A segmented control, or a menu at accessibility text sizes, where segments would
    /// truncate their labels.
    @ViewBuilder
    private func choicePicker<Option: Hashable, Label: View>(
        _ title: LocalizedStringKey, selection: Binding<Option>, options: [Option],
        label: @escaping (Option) -> Label
    ) -> some View {
        let picker = Picker(title, selection: selection) {
            ForEach(options, id: \.self) { label($0).tag($0) }
        }
        if dynamicTypeSize.isAccessibilitySize {
            picker.pickerStyle(.menu)
        } else {
            picker.pickerStyle(.segmented)
        }
    }

    private func done() {
        focus = nil
        showsAllProblems = true
        guard case .success(let step) = result, step.validate(for: activity).isEmpty else {
            AccessibilityNotification.Announcement(
                String(localized: "Some values need to be fixed.")
            ).post()
            return
        }
        onDone(step)
        dismiss()
    }
}

#Preview("Step") {
    StepEditor(
        form: StepForm(.makeDefault(phase: .active, for: .running), locale: .current),
        isNew: true, activity: .running
    ) { _ in }
}
