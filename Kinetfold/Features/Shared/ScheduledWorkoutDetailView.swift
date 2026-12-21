import SwiftData
import SwiftUI

/// A scheduled workout or rest day: when it is, its status, where it comes from, the
/// workout as scheduled, and the actions for this one day.
///
/// Everything here is about this one occurrence. Its plan is changed in the plan
/// editor; the screen says which of the two the user is changing.
struct ScheduledWorkoutDetailView: View {
    /// A query for the one occurrence with the ID. If it is removed, the result becomes
    /// empty and the view shows a placeholder.
    @Query private var matches: [ScheduledWorkout]

    init(occurrenceID: UUID) {
        _matches = Query(filter: #Predicate<ScheduledWorkout> { $0.id == occurrenceID })
    }

    var body: some View {
        if let occurrence = matches.first {
            ScheduledWorkoutDetailContent(occurrence: occurrence)
        } else {
            ContentUnavailableView(
                "Workout Not Found", systemImage: "questionmark.folder",
                description: Text("This scheduled workout was removed."))
        }
    }
}

private struct ScheduledWorkoutDetailContent: View {
    let occurrence: ScheduledWorkout

    @State private var sheet: OccurrenceSheet?
    @State private var occurrenceToCancel: ScheduledWorkout?
    @State private var error: SaveError?

    @Environment(\.today) private var today
    @Environment(\.modelContext) private var modelContext

    private var actions: OccurrenceActionRunner {
        OccurrenceActionRunner(modelContext: modelContext, error: $error)
    }

    var body: some View {
        let result = Result { try occurrence.snapshot() }
        List {
            Section {
                if let day = occurrence.day {
                    LabeledContent(
                        "Date",
                        value: day.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
                    )
                    if let time = occurrence.time {
                        LabeledContent("Time", value: time.formatted(on: day))
                    }
                }
                if let status = occurrence.calendarStatus(today: today), status != .rest {
                    LabeledContent("Status") {
                        // An HStack rather than a `Label`: inside `LabeledContent`, a label
                        // takes the accent color and extra height.
                        HStack(spacing: 6) {
                            Image(systemName: status.systemImage)
                            Text(status.title)
                        }
                    }
                }
                if let plan = occurrence.plan {
                    // Opens the plan, where the pattern is edited, as opposed to this day.
                    NavigationLink(value: PlanRoute.plan(plan.id)) {
                        LabeledContent("Plan") { Text(verbatim: plan.name) }
                    }
                    .accessibilityHint(Text("Opens the training plan"))
                    .accessibilityIdentifier("occurrence-plan")
                } else {
                    LabeledContent("Plan") { Text("Added by hand") }
                }
            } footer: {
                notes
            }
            if occurrence.kind == .workout {
                switch result {
                case .success(let snapshot):
                    WorkoutContentList(snapshot: snapshot)
                case .failure(let error):
                    Section {
                        ContentUnavailableView {
                            Label(
                                "Can’t Read This Workout", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(WorkoutErrorText.message(for: error))
                        }
                    }
                }
            }
        }
        .navigationTitle(title(result))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { actionsMenu(snapshot: try? result.get()) }
        }
        .occurrenceSheets($sheet)
        .cancelOccurrenceConfirmation($occurrenceToCancel) { actions.cancel($0) }
        .occurrenceErrorAlert($error)
    }

    /// The actions for this day. Each one is also available without gestures here,
    /// whatever the calendar rows offer by swiping.
    private func actionsMenu(snapshot: WorkoutSnapshot?) -> some View {
        let can = occurrence.capabilities
        let position = try? occurrence.positionInDay(in: modelContext)
        return Menu {
            Section {
                Button("Reschedule", systemImage: "calendar") {
                    sheet = .reschedule(occurrence)
                }
                .disabled(!can.canChangePlan)
                if occurrence.kind == .workout {
                    Button("Replace Workout", systemImage: "arrow.left.arrow.right") {
                        sheet = .replace(occurrence)
                    }
                    .disabled(!can.canChangePlan)
                    Button("Edit for This Day", systemImage: "pencil") {
                        if let snapshot { sheet = .edit(occurrence, snapshot) }
                    }
                    .disabled(!can.canEditWorkout)
                }
            }
            if let position, position.count > 1 {
                Section {
                    Button("Move Up", systemImage: "arrow.up") { actions.move(occurrence, by: -1) }
                        .disabled(!can.canMove || position.position == 0)
                    Button("Move Down", systemImage: "arrow.down") {
                        actions.move(occurrence, by: 1)
                    }
                    .disabled(!can.canMove || position.position == position.count - 1)
                }
            }
            Section {
                if can.canUndoSkip {
                    Button("Undo Skip", systemImage: "arrow.uturn.backward") {
                        actions.undoSkip(occurrence)
                    }
                } else {
                    Button("Skip", systemImage: "forward.end") { actions.skip(occurrence) }
                        .disabled(!can.canSkip)
                }
                Button("Cancel Workout", systemImage: "xmark.circle", role: .destructive) {
                    occurrenceToCancel = occurrence
                }
                .disabled(!can.canCancel)
            }
        } label: {
            Label("Actions", systemImage: "ellipsis")
        }
        .accessibilityIdentifier("occurrence-actions")
    }

    private func title(_ result: Result<WorkoutSnapshot, any Error>) -> Text {
        switch occurrence.kind {
        case .rest: Text("Rest Day")
        case .workout:
            (try? result.get()).map { Text(verbatim: $0.title) } ?? Text("Unreadable Workout")
        case nil: Text("Unreadable Entry")
        }
    }

    /// What the user changed about this occurrence, and whether the library's version
    /// of the workout has changed since it was scheduled.
    @ViewBuilder
    private var notes: some View {
        let templateChanged =
            !occurrence.isCustomized
            && occurrence.template.map { $0.contentRevision != occurrence.sourceTemplateRevision }
                == true
        let slotTemplateID = occurrence.plan?.entries?
            .first { $0.id == occurrence.sourceEntryID }?.template?.id
        let isReplaced =
            occurrence.isCustomized && slotTemplateID != nil
            && occurrence.template?.id != slotTemplateID
        VStack(alignment: .leading, spacing: 4) {
            if isReplaced {
                Text("You replaced this workout for this day only.")
            } else if occurrence.isCustomized {
                Text("You changed this workout for this day only.")
            }
            if occurrence.isRescheduled {
                Text("You moved this workout.")
            }
            if templateChanged {
                Text("The workout in your library has changed since this was scheduled.")
            }
            if occurrence.planningStatus == .cancelled {
                Text("You cancelled this workout. It stays in your records.")
            } else if occurrence.hasStartedOrCompletedSession {
                Text("This workout has been started, so it can no longer be moved or changed.")
            } else if occurrence.sourceEntryID != nil {
                Text(
                    "Actions here change this day only. Changes to the plan do not undo them.")
            }
        }
    }
}
