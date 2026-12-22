import SwiftData
import SwiftUI

/// Schedules a workout from the library, or marks a rest day, on one day outside any
/// plan. The same workout can be scheduled any number of times; each scheduled workout
/// gets its own copy of the workout.
struct ScheduleSheet: View {
    enum Kind: Hashable {
        case workout
        case rest
    }

    let kind: Kind

    @State private var day: LocalDate
    @State private var templateID: UUID?
    @State private var hasTime = false
    @State private var time = LocalTime(hour: 18, minute: 0)!
    @State private var saveError: SaveError?

    @Query private var templates: [WorkoutTemplate]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    init(kind: Kind, day: LocalDate) {
        self.kind = kind
        _day = State(initialValue: day)
    }

    var body: some View {
        NavigationStack {
            Form {
                if kind == .workout {
                    Section {
                        WorkoutPicker(selection: $templateID)
                    } footer: {
                        Text("This workout is added to this day only, not to a training plan.")
                    }
                }
                Section {
                    DatePicker(
                        "Date", selection: $day.asDate, in: LocalDate.schedulingRange,
                        displayedComponents: .date)
                    if kind == .workout {
                        Toggle("Time", isOn: $hasTime.animation())
                            .accessibilityIdentifier("schedule-has-time")
                        if hasTime {
                            DatePicker(
                                "Start Time", selection: $time.asDate(on: day),
                                displayedComponents: .hourAndMinute)
                        }
                    }
                } footer: {
                    if kind == .rest {
                        Text("A rest day only marks the day. Workouts on it stay scheduled.")
                    }
                }
            }
            .navigationTitle(kind == .workout ? Text("Schedule Workout") : Text("Add Rest Day"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save)
                        .disabled(kind == .workout && templateID == nil)
                        .accessibilityIdentifier("schedule-add")
                }
            }
            .alert("Could Not Save", isPresented: .present($saveError), presenting: saveError) {
                _ in
                Button("OK") {}
            } message: { error in
                Text(WorkoutErrorText.message(for: error.error))
            }
        }
    }

    private func save() {
        do {
            switch kind {
            case .workout:
                guard let template = templates.first(where: { $0.id == templateID }) else {
                    return
                }
                try ScheduledWorkout.schedule(
                    template, on: day, at: hasTime ? time : nil, now: .now, in: modelContext)
            case .rest:
                try ScheduledWorkout.scheduleRestDay(on: day, now: .now, in: modelContext)
            }
            dismiss()
        } catch {
            saveError = SaveError(error: error)
        }
    }
}
