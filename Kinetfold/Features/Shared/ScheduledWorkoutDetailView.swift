import SwiftData
import SwiftUI

/// A scheduled workout or rest day, read-only: when it is, its status, where it comes
/// from, and the workout as scheduled.
///
/// Everything here is about this one occurrence. Actions (reschedule, skip, cancel,
/// customize) come with the calendar.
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

    @Environment(\.today) private var today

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
                LabeledContent("Plan") {
                    if let plan = occurrence.plan {
                        Text(verbatim: plan.name)
                    } else {
                        Text("Added by hand")
                    }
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
        if occurrence.isCustomized || occurrence.isRescheduled || templateChanged {
            VStack(alignment: .leading, spacing: 4) {
                if occurrence.isCustomized {
                    Text("You changed this workout for this day only.")
                }
                if occurrence.isRescheduled {
                    Text("You moved this workout.")
                }
                if templateChanged {
                    Text("The workout in your library has changed since this was scheduled.")
                }
            }
        }
    }
}
