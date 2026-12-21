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
struct DaySection: View {
    let day: LocalDate
    /// The day's occurrences, in display order.
    let occurrences: [ScheduledWorkout]

    @Environment(\.today) private var today

    var body: some View {
        Section {
            if occurrences.isEmpty {
                Text("Nothing planned")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("calendar-free-day")
            } else {
                ForEach(occurrences) { occurrence in
                    NavigationLink(value: ScheduleRoute.occurrence(occurrence.id)) {
                        ScheduledWorkoutRow(occurrence: occurrence, today: today)
                    }
                    .accessibilityIdentifier("calendar-occurrence")
                }
            }
        } header: {
            DayHeader(day: day, isToday: day == today)
        }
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
