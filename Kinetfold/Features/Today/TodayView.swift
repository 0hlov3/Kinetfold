import SwiftData
import SwiftUI

/// What is planned for the current day: the workouts in their planned order, a rest
/// day, or a free day with the next workout.
///
/// "Today" comes from the environment (`CurrentDay`), so this screen moves to the next
/// day at midnight while it is on screen, together with every other view.
struct TodayView: View {
    @Environment(\.today) private var today
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            TodaySchedule(day: today)
                .navigationTitle("Today")
                .navigationSubtitle(subtitle)
                .navigationDestination(for: ScheduleRoute.self) { route in
                    switch route {
                    case .occurrence(let id): ScheduledWorkoutDetailView(occurrenceID: id)
                    }
                }
        }
    }

    /// The date, abbreviated at accessibility sizes so it fits on one line there.
    private var subtitle: String {
        dynamicTypeSize.isAccessibilitySize
            ? today.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            : today.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }
}

/// The schedule of one day.
///
/// The `@Query` is built in `init` from `day`: when the day changes, SwiftUI creates
/// this view again with a new query, much like restarting a watch with a new selector.
private struct TodaySchedule: View {
    let day: LocalDate

    @Query private var occurrences: [ScheduledWorkout]

    init(day: LocalDate) {
        self.day = day
        let key = day.dayKey
        _occurrences = Query(filter: #Predicate<ScheduledWorkout> { $0.dayKey == key })
    }

    var body: some View {
        // Cancelled occurrences are kept in the store but are no longer on the schedule.
        let visible = occurrences.filter { $0.planningStatus != .cancelled }
            .sorted { $0.dayOrderKey < $1.dayOrderKey }
        let workouts = visible.filter { $0.kind != .rest }
        let isRestDay = visible.contains { $0.kind == .rest }

        if !workouts.isEmpty {
            List {
                Section {
                    ForEach(workouts) { occurrence in
                        NavigationLink(value: ScheduleRoute.occurrence(occurrence.id)) {
                            ScheduledWorkoutRow(occurrence: occurrence, today: day)
                        }
                        .accessibilityIdentifier("today-workout")
                    }
                } footer: {
                    if isRestDay {
                        Text("Today is also marked as a rest day.")
                    }
                }
            }
        } else if isRestDay {
            ScrollableEmptyState {
                ContentUnavailableView {
                    Label("Rest Day", systemImage: "moon.zzz")
                } description: {
                    Text("Today is a planned rest day.")
                } actions: {
                    NextWorkoutLink(after: day)
                }
            }
        } else {
            ScrollableEmptyState {
                ContentUnavailableView {
                    Label("Nothing Planned Today", systemImage: "calendar.badge.checkmark")
                } description: {
                    Text("Workouts you schedule for today will appear here.")
                } actions: {
                    NextWorkoutLink(after: day)
                }
            }
        }
    }
}

/// Centers an empty state, and lets it scroll when it is taller than the screen, as it
/// is at the largest text sizes with the next workout below it. Without scrolling, the
/// link would end up under the tab bar.
private struct ScrollableEmptyState<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// A link to the next planned workout after `day`, if there is one.
private struct NextWorkoutLink: View {
    let day: LocalDate

    @Query private var upcoming: [ScheduledWorkout]

    init(after day: LocalDate) {
        self.day = day
        let key = day.dayKey
        let workout = OccurrenceKind.workout.rawValue
        let planned = PlanningStatus.planned.rawValue
        var descriptor = FetchDescriptor<ScheduledWorkout>(
            predicate: #Predicate {
                $0.dayKey > key && $0.kindRaw == workout && $0.statusRaw == planned
            },
            sortBy: [SortDescriptor(\.dayKey), SortDescriptor(\.orderInDay)])
        // Enough to find the first workout of the next day with any, even when several
        // share an `orderInDay`; `DayOrderKey` decides among them.
        descriptor.fetchLimit = 10
        _upcoming = Query(descriptor)
    }

    var body: some View {
        // A workout done ahead of its day is still `planned`; it is not "next".
        let remaining = upcoming.filter { !$0.hasStartedOrCompletedSession }
        let firstDay = remaining.first?.dayKey
        if let next = remaining.filter({ $0.dayKey == firstDay }).min(by: {
            $0.dayOrderKey < $1.dayOrderKey
        }), let nextDay = next.day {
            let title = (try? next.snapshot().title) ?? String(localized: "Unreadable Workout")
            NavigationLink(value: ScheduleRoute.occurrence(next.id)) {
                Text(
                    "Next: \(title), \(nextDay.formatted(.dateTime.weekday(.wide).month(.wide).day()))"
                )
                .multilineTextAlignment(.center)
            }
            .accessibilityIdentifier("next-workout")
        }
    }
}

#Preview {
    TodayView()
}
