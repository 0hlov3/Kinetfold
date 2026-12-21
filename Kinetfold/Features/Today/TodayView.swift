import SwiftUI

/// Shows what is planned for the current day.
///
/// Scheduling does not exist yet, so this view shows the current training week and an
/// empty state.
struct TodayView: View {
    /// The date the view treats as "today". It is refreshed when the app becomes active
    /// again, so the week is not stale after the app spent the night in the background.
    @State private var today = Date.now

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.calendar) private var calendar

    private var week: TrainingWeek {
        TrainingWeek(containing: today, calendar: calendar)
    }

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Nothing Planned Today", systemImage: "calendar.badge.checkmark")
            } description: {
                Text("Workouts you schedule for today will appear here.")
            }
            .navigationTitle("Today")
            .navigationSubtitle(week.formattedDateRange)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                today = .now
            }
        }
    }
}

extension TrainingWeek {
    /// The week as a compact, localized date range, such as "Dec 14 – 20".
    fileprivate var formattedDateRange: String {
        (firstDay..<lastDay).formatted(.interval.month(.abbreviated).day())
    }
}

#Preview {
    TodayView()
}
