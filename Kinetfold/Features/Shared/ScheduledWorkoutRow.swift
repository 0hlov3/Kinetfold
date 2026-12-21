import SwiftUI

/// Where screens that list scheduled workouts can navigate to.
enum ScheduleRoute: Hashable {
    /// A scheduled workout, by its stable ID. The detail screen looks it up, so one that
    /// was removed shows a placeholder instead of crashing.
    case occurrence(UUID)
}

extension View {
    /// The screens a list of scheduled workouts can push, including a workout's plan.
    func scheduleDestinations() -> some View {
        navigationDestination(for: ScheduleRoute.self) { route in
            switch route {
            case .occurrence(let id): ScheduledWorkoutDetailView(occurrenceID: id)
            }
        }
        .planDestinations()
    }
}

/// A scheduled workout or rest day: its activity, title, time, summary, and status.
///
/// Used by Today and the calendar.
struct ScheduledWorkoutRow: View {
    let occurrence: ScheduledWorkout
    let today: LocalDate

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Decoding one snapshot is cheap. If it cannot be read, the row says so instead
        // of showing defaults.
        let snapshot = occurrence.kind == .workout ? try? occurrence.snapshot() : nil
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // At the largest text sizes the icon would squeeze the text; the details
                // name the activity anyway.
                text(snapshot)
            } else {
                Label {
                    text(snapshot)
                } icon: {
                    icon(snapshot)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func icon(_ snapshot: WorkoutSnapshot?) -> some View {
        if occurrence.kind == .rest {
            Image(systemName: "moon.zzz")
                .foregroundStyle(.secondary)
        } else if let snapshot {
            Image(systemName: snapshot.activity.systemImage)
                .foregroundStyle(snapshot.activity.color)
        } else {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
    }

    private func text(_ snapshot: WorkoutSnapshot?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            title(snapshot)
                .font(.body)
            if let details = details(snapshot) {
                Text(verbatim: details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if occurrence.kind == .workout, snapshot == nil {
                Label("Can’t read this workout", systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
            if let status = occurrence.calendarStatus(today: today), status != .rest {
                Label {
                    Text(status.title)
                } icon: {
                    Image(systemName: status.systemImage)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func title(_ snapshot: WorkoutSnapshot?) -> Text {
        switch occurrence.kind {
        case .rest: Text("Rest Day")
        case .workout: snapshot.map { Text(verbatim: $0.title) } ?? Text("Unreadable Workout")
        case nil: Text("Unreadable Entry")
        }
    }

    /// "07:00 · Running · 45 min", leaving out what is not there.
    private func details(_ snapshot: WorkoutSnapshot?) -> String? {
        var parts: [String] = []
        if let time = occurrence.time, let day = occurrence.day {
            parts.append(time.formatted(on: day))
        }
        if let snapshot {
            parts.append(snapshot.activityName)
            parts.append(snapshot.summaryText)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
