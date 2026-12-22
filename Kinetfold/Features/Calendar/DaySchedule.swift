import SwiftData
import SwiftUI

/// The occurrences of one day in their order (`orderInDay`), never re-sorted by time.
/// Cancelled occurrences are left out unless `showsCancelled` is set.
func visibleOccurrences(
    _ occurrences: [ScheduledWorkout], showsCancelled: Bool
) -> [ScheduledWorkout] {
    occurrences
        .filter { showsCancelled || $0.planningStatus != .cancelled }
        .sorted { $0.dayOrderKey < $1.dayOrderKey }
}

/// One day of the calendar: its header and its rows, or a note that nothing is
/// planned. A rest day is a row of its own ("Rest Day"), so a rest day and a free day
/// look different.
///
/// Rows can be skipped and cancelled by swiping; the same actions, and moving within the
/// day, are VoiceOver actions and context menu items too, and all of them are on the
/// detail screen.
struct DaySection: View {
    let day: LocalDate
    /// The day's occurrences, in display order.
    let occurrences: [ScheduledWorkout]

    @State private var occurrenceToCancel: ScheduledWorkout?
    @State private var error: SaveError?

    @Environment(\.today) private var today
    @Environment(\.modelContext) private var modelContext

    private var actions: OccurrenceActionRunner {
        OccurrenceActionRunner(modelContext: modelContext, error: $error)
    }

    var body: some View {
        Section {
            if occurrences.isEmpty {
                Text("Nothing planned")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("calendar-free-day")
            } else {
                ForEach(Array(occurrences.enumerated()), id: \.element.id) { index, occurrence in
                    row(occurrence, at: index)
                }
            }
        } header: {
            DayHeader(day: day, isToday: day == today)
        }
        .cancelOccurrenceConfirmation($occurrenceToCancel) { actions.cancel($0) }
        .occurrenceErrorAlert($error)
    }

    private func row(_ occurrence: ScheduledWorkout, at index: Int) -> some View {
        let can = occurrence.capabilities
        return NavigationLink(value: ScheduleRoute.occurrence(occurrence.id)) {
            ScheduledWorkoutRow(occurrence: occurrence, today: today)
        }
        .accessibilityIdentifier("calendar-occurrence")
        .swipeActions(edge: .leading) {
            if can.canUndoSkip {
                Button("Undo Skip", systemImage: "arrow.uturn.backward") {
                    actions.undoSkip(occurrence)
                }
                .tint(.blue)
            } else if can.canSkip {
                Button("Skip", systemImage: "forward.end") { actions.skip(occurrence) }
                    .tint(.orange)
            }
        }
        .swipeActions(edge: .trailing) {
            if can.canCancel {
                Button("Cancel Workout", systemImage: "xmark.circle", role: .destructive) {
                    occurrenceToCancel = occurrence
                }
            }
        }
        .rowActions(rowActions(for: occurrence, at: index, can: can))
    }

    private func rowActions(
        for occurrence: ScheduledWorkout, at index: Int, can: ScheduledWorkout.Capabilities
    ) -> [RowAction] {
        // Cancelled occurrences are not part of the day's order.
        let ordered = occurrences.filter { $0.planningStatus != .cancelled }
        let position = ordered.firstIndex { $0.id == occurrence.id }
        var result: [RowAction] = []
        if can.canMove, let position, position > 0 {
            result.append(.moveUp { actions.move(occurrence, by: -1) })
        }
        if can.canMove, let position, position < ordered.count - 1 {
            result.append(.moveDown { actions.move(occurrence, by: 1) })
        }
        if can.canSkip {
            result.append(
                RowAction(title: "Skip", systemImage: "forward.end") { actions.skip(occurrence) })
        }
        if can.canUndoSkip {
            result.append(
                RowAction(title: "Undo Skip", systemImage: "arrow.uturn.backward") {
                    actions.undoSkip(occurrence)
                })
        }
        if can.canCancel {
            result.append(
                RowAction(title: "Cancel Workout", systemImage: "xmark.circle", role: .destructive)
                {
                    occurrenceToCancel = occurrence
                })
        }
        return result
    }
}

/// "Monday, December 21", followed by "Today" on the current day.
struct DayHeader: View {
    let day: LocalDate
    let isToday: Bool

    var body: some View {
        let date = Text(verbatim: day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        Group {
            if isToday {
                Text("\(date) · Today")
            } else {
                date
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}
