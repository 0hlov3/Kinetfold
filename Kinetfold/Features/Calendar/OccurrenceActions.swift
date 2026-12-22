import SwiftData
import SwiftUI

// Actions on one scheduled occurrence, shared by the calendar rows and the detail
// screen. Everything here changes this occurrence on its day only; the plan it came from
// is changed in the plan editor.

extension ScheduledWorkout {
    /// What the user may still do with this occurrence. The domain operations enforce
    /// the same rules; the UI uses these to offer only what will work.
    struct Capabilities {
        /// Planned and never started: day, time, and workout can change.
        var canChangePlan = false
        var canSkip = false
        var canUndoSkip = false
        var canCancel = false
        /// On the schedule and never started.
        var canMove = false
        /// A planned workout whose content can be read, so it can be edited or replaced.
        var canEditWorkout = false
    }

    var capabilities: Capabilities {
        guard let planningStatus, kind != nil else { return Capabilities() }
        let started = hasStartedOrCompletedSession
        let planned = planningStatus == .planned && !started
        return Capabilities(
            canChangePlan: planned,
            canSkip: planned,
            canUndoSkip: planningStatus == .skipped,
            canCancel: planned,
            canMove: planningStatus != .cancelled && !started,
            canEditWorkout: planned && kind == .workout && (try? snapshot()) != nil)
    }

    /// The name shown in confirmations and announcements.
    var displayTitle: String {
        switch kind {
        case .rest: String(localized: "Rest Day")
        case .workout: (try? snapshot().title) ?? String(localized: "Unreadable Workout")
        case nil: String(localized: "Unreadable Entry")
        }
    }
}

/// A sheet for one occurrence.
enum OccurrenceSheet: Identifiable {
    case reschedule(ScheduledWorkout)
    case replace(ScheduledWorkout)
    case edit(ScheduledWorkout, WorkoutSnapshot)

    var id: String {
        switch self {
        case .reschedule(let occurrence): "reschedule-\(occurrence.id)"
        case .replace(let occurrence): "replace-\(occurrence.id)"
        case .edit(let occurrence, _): "edit-\(occurrence.id)"
        }
    }
}

/// The occurrence actions that do not need a sheet, with their outcome reported.
struct OccurrenceActionRunner {
    let modelContext: ModelContext
    @Binding var error: SaveError?

    func skip(_ occurrence: ScheduledWorkout) {
        run { try occurrence.skip(now: .now, in: modelContext) }
    }

    func undoSkip(_ occurrence: ScheduledWorkout) {
        run { try occurrence.unskip(now: .now, in: modelContext) }
    }

    func cancel(_ occurrence: ScheduledWorkout) {
        run { try occurrence.cancel(now: .now, in: modelContext) }
    }

    /// Moves the occurrence `offset` places within its day (-1 is up).
    func move(_ occurrence: ScheduledWorkout, by offset: Int) {
        run {
            let (position, _) = try occurrence.positionInDay(in: modelContext)
            try occurrence.move(toPosition: position + offset, now: .now, in: modelContext)
        }
    }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            self.error = SaveError(error: error)
        }
    }
}

extension View {
    /// Asks before cancelling `occurrence`: cancelling is final in this version.
    func cancelOccurrenceConfirmation(
        _ occurrence: Binding<ScheduledWorkout?>, perform: @escaping (ScheduledWorkout) -> Void
    ) -> some View {
        confirmationDialog(
            Text("Cancel “\(occurrence.wrappedValue?.displayTitle ?? "")”?"),
            isPresented: .present(occurrence), titleVisibility: .visible,
            presenting: occurrence.wrappedValue
        ) { occurrence in
            Button("Cancel Workout", role: .destructive) { perform(occurrence) }
                .accessibilityIdentifier("confirm-cancel-occurrence")
            Button("Keep Workout", role: .cancel) {}
        } message: { occurrence in
            if occurrence.sourceEntryID != nil {
                Text(
                    "It is removed from the schedule and its plan will not schedule it again. This cannot be undone. To keep it for later, skip it instead."
                )
            } else {
                Text(
                    "It is removed from the schedule. This cannot be undone. To keep it for later, skip it instead."
                )
            }
        }
    }

    /// Reports a failed occurrence action.
    func occurrenceErrorAlert(_ error: Binding<SaveError?>) -> some View {
        alert(
            "Could Not Change the Workout", isPresented: .present(error),
            presenting: error.wrappedValue
        ) { _ in
            Button("OK") {}
        } message: { error in
            Text(WorkoutErrorText.message(for: error.error))
        }
    }

    /// Presents the sheets of `OccurrenceSheet`.
    func occurrenceSheets(_ sheet: Binding<OccurrenceSheet?>) -> some View {
        self.sheet(item: sheet) { sheet in
            switch sheet {
            case .reschedule(let occurrence): RescheduleSheet(occurrence: occurrence)
            case .replace(let occurrence): ReplaceSheet(occurrence: occurrence)
            case .edit(let occurrence, let snapshot):
                WorkoutEditor(mode: .occurrence(occurrence), workout: snapshot)
            }
        }
    }
}

/// Moves one occurrence to another day or time.
struct RescheduleSheet: View {
    let occurrence: ScheduledWorkout

    @State private var day: LocalDate
    @State private var hasTime: Bool
    @State private var time: LocalTime
    @State private var error: SaveError?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    init(occurrence: ScheduledWorkout) {
        self.occurrence = occurrence
        let day = occurrence.day ?? LocalDate(.now, in: .autoupdatingCurrent)
        _day = State(initialValue: day)
        _hasTime = State(initialValue: occurrence.time != nil)
        _time = State(initialValue: occurrence.time ?? LocalTime(hour: 18, minute: 0)!)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "Date", selection: $day.asDate, in: LocalDate.schedulingRange,
                        displayedComponents: .date)
                    if occurrence.kind == .workout {
                        Toggle("Time", isOn: $hasTime.animation())
                        if hasTime {
                            DatePicker(
                                "Start Time", selection: $time.asDate(on: day),
                                displayedComponents: .hourAndMinute)
                        }
                    }
                } footer: {
                    if occurrence.sourceEntryID != nil {
                        Text(
                            "Only this workout moves. Its plan stays as it is and will not move it back."
                        )
                    }
                }
            }
            .navigationTitle("Reschedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                        .accessibilityIdentifier("reschedule-done")
                }
            }
            .occurrenceErrorAlert($error)
        }
    }

    private func save() {
        do {
            try occurrence.reschedule(
                to: day, at: hasTime && occurrence.kind == .workout ? time : nil, now: .now,
                in: modelContext)
            dismiss()
        } catch {
            self.error = SaveError(error: error)
        }
    }
}

/// Replaces one occurrence's workout with another workout from the library.
struct ReplaceSheet: View {
    let occurrence: ScheduledWorkout

    @State private var templateID: UUID?
    @State private var error: SaveError?

    @Query private var templates: [WorkoutTemplate]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WorkoutPicker(selection: $templateID)
                } footer: {
                    if let day = occurrence.day {
                        Text(
                            "Replaces the workout on \(day.formatted(.dateTime.weekday(.wide).month(.wide).day())) only. The plan and the workouts in your library stay as they are."
                        )
                    }
                }
            }
            .navigationTitle("Replace Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Replace", action: save)
                        .disabled(templateID == nil)
                        .accessibilityIdentifier("replace-done")
                }
            }
            .occurrenceErrorAlert($error)
        }
    }

    private func save() {
        guard let template = templates.first(where: { $0.id == templateID }) else { return }
        do {
            try occurrence.replace(with: template, now: .now, in: modelContext)
            dismiss()
        } catch {
            self.error = SaveError(error: error)
        }
    }
}
