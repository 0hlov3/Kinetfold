import SwiftData
import SwiftUI

/// The schedule, as a week of days or a month, with the training plans one level down.
///
/// Rows, statuses, and "today" are the same as on the Today tab: the rows are
/// `ScheduledWorkoutRow`, and the current day comes from the environment, so the
/// calendar moves to the next day at midnight together with Today.
struct CalendarView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case week
        case month

        var id: Self { self }

        var title: LocalizedStringResource {
            switch self {
            case .week: "Week"
            case .month: "Month"
            }
        }
    }

    @State private var mode: Mode = .week
    /// A day in the week shown; `nil` shows the current week.
    @State private var weekAnchor: LocalDate?
    /// The day selected in the month view; `nil` selects today.
    @State private var selectedDay: LocalDate?
    /// A day in the month shown; `nil` shows the current month.
    @State private var visibleMonth: LocalDate?
    @State private var showsCancelled = false
    @State private var sheet: CalendarSheet?

    @Environment(\.today) private var today
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var firstWeekday: ISOWeekday { ISOWeekday(firstWeekdayOf: calendar) }
    private var week: [LocalDate] {
        CalendarGrid.week(containing: weekAnchor ?? today, firstWeekday: firstWeekday)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    modePicker
                    if mode == .week { weekNavigation }
                }
                switch mode {
                case .week:
                    WeekSchedule(days: week, showsCancelled: showsCancelled)
                case .month:
                    MonthSchedule(
                        selection: selectedDayBinding, visibleMonth: visibleMonthBinding,
                        firstWeekday: firstWeekday, showsCancelled: showsCancelled)
                }
                Section {
                    Toggle("Show Cancelled Workouts", isOn: $showsCancelled)
                }
            }
            .navigationTitle("Calendar")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(value: PlanRoute.list) {
                        Label("Training Plans", systemImage: "list.bullet.rectangle")
                    }
                    .accessibilityIdentifier("training-plans")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Today", action: showToday)
                        .disabled(isShowingToday)
                        .accessibilityIdentifier("calendar-today")
                }
                ToolbarItem(placement: .topBarTrailing) { addMenu }
            }
            .scheduleDestinations()
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .workout(let day): ScheduleSheet(kind: .workout, day: day)
            case .rest(let day): ScheduleSheet(kind: .rest, day: day)
            case .plan: PlanEditor(plan: nil, today: today)
            }
        }
    }

    // MARK: Controls

    @ViewBuilder
    private var modePicker: some View {
        // Segments get too narrow at the largest text sizes; a menu fits there.
        if dynamicTypeSize.isAccessibilitySize {
            Picker("View", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
        } else {
            Picker("View", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("calendar-mode")
        }
    }

    private var weekNavigation: some View {
        HStack {
            Button {
                weekAnchor = CalendarGrid.shift(week[0], weeks: -1)
            } label: {
                Label("Previous Week", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
                    // The chevron alone is far smaller than a 44 pt hit target.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("previous-week")
            Spacer()
            Text(verbatim: weekTitle)
                .font(.headline)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("week-title")
            Spacer()
            Button {
                weekAnchor = CalendarGrid.shift(week[0], weeks: 1)
            } label: {
                Label("Next Week", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    // The chevron alone is far smaller than a 44 pt hit target.
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("next-week")
        }
        // Without it, a tap anywhere in the row would trigger both buttons.
        .buttonStyle(.borderless)
    }

    /// "Dec 21 – 27, 2026", in the user's locale.
    private var weekTitle: String {
        let start = week[0].startOfDay(in: .autoupdatingCurrent)
        let end = week[6].startOfDay(in: .autoupdatingCurrent)
        return (start..<end.addingTimeInterval(1)).formatted(
            .interval.day().month(.abbreviated).year())
    }

    private var addMenu: some View {
        Menu {
            Button("Schedule Workout", systemImage: "plus") { sheet = .workout(focusedDay) }
                .accessibilityIdentifier("schedule-workout")
            Button("Add Rest Day", systemImage: "moon.zzz") { sheet = .rest(focusedDay) }
                .accessibilityIdentifier("add-rest-day")
            Divider()
            Button("New Training Plan", systemImage: "calendar.badge.plus") { sheet = .plan }
                .accessibilityIdentifier("new-plan-from-calendar")
        } label: {
            Label("Add", systemImage: "plus")
        }
        .accessibilityIdentifier("calendar-add")
    }

    // MARK: State

    private var selectedDayBinding: Binding<LocalDate> {
        Binding {
            selectedDay ?? today
        } set: {
            selectedDay = $0
        }
    }

    private var visibleMonthBinding: Binding<LocalDate> {
        Binding {
            visibleMonth ?? selectedDay ?? today
        } set: {
            visibleMonth = $0
        }
    }

    /// The day new workouts go to by default: the selected day in the month view, and
    /// today or the first day of the week in the week view.
    private var focusedDay: LocalDate {
        switch mode {
        case .week: week.contains(today) ? today : week[0]
        case .month: selectedDay ?? today
        }
    }

    private var isShowingToday: Bool {
        switch mode {
        case .week: week.contains(today)
        case .month:
            selectedDayBinding.wrappedValue == today
                && CalendarGrid.month(containing: visibleMonthBinding.wrappedValue)
                    .contains(today)
        }
    }

    private func showToday() {
        weekAnchor = nil
        selectedDay = nil
        visibleMonth = nil
    }
}

/// What the calendar presents in a sheet.
private enum CalendarSheet: Identifiable {
    case workout(LocalDate)
    case rest(LocalDate)
    case plan

    var id: String {
        switch self {
        case .workout(let day): "workout-\(day)"
        case .rest(let day): "rest-\(day)"
        case .plan: "plan"
        }
    }
}

/// The seven days of a week, each with its occurrences.
///
/// The query covers the week and is built in `init`: when the week changes, SwiftUI
/// makes this view again with a new query.
private struct WeekSchedule: View {
    let days: [LocalDate]
    let showsCancelled: Bool

    @Query private var occurrences: [ScheduledWorkout]

    init(days: [LocalDate], showsCancelled: Bool) {
        self.days = days
        self.showsCancelled = showsCancelled
        let first = days.first?.dayKey ?? 0
        let last = days.last?.dayKey ?? 0
        _occurrences = Query(
            filter: #Predicate<ScheduledWorkout> { $0.dayKey >= first && $0.dayKey <= last })
    }

    var body: some View {
        let byDay = Dictionary(grouping: occurrences, by: \.dayKey)
        ForEach(days, id: \.self) { day in
            DaySection(
                day: day,
                occurrences: visibleOccurrences(
                    byDay[day.dayKey] ?? [], showsCancelled: showsCancelled))
        }
    }
}

/// The month calendar and the list of the selected day.
private struct MonthSchedule: View {
    @Binding var selection: LocalDate
    @Binding var visibleMonth: LocalDate
    let firstWeekday: ISOWeekday
    let showsCancelled: Bool

    var body: some View {
        MonthMarkers(
            selection: $selection, visibleMonth: $visibleMonth,
            grid: CalendarGrid.monthGrid(containing: visibleMonth, firstWeekday: firstWeekday))
        SelectedDay(day: selection, showsCancelled: showsCancelled)
    }
}

/// The calendar, with the markers of the days it shows.
private struct MonthMarkers: View {
    @Binding var selection: LocalDate
    @Binding var visibleMonth: LocalDate

    @Query private var occurrences: [ScheduledWorkout]

    init(
        selection: Binding<LocalDate>, visibleMonth: Binding<LocalDate>,
        grid: ClosedRange<LocalDate>
    ) {
        _selection = selection
        _visibleMonth = visibleMonth
        let first = grid.lowerBound.dayKey
        let last = grid.upperBound.dayKey
        _occurrences = Query(
            filter: #Predicate<ScheduledWorkout> { $0.dayKey >= first && $0.dayKey <= last })
    }

    var body: some View {
        let markers = Dictionary(grouping: occurrences, by: \.dayKey)
            .mapValues { DayMarker(visibleOccurrences($0, showsCancelled: false)) }
        Section {
            MonthCalendar(selection: $selection, visibleMonth: $visibleMonth, markers: markers)
        }
    }
}

/// The selected day's occurrences, as in the week view.
private struct SelectedDay: View {
    let day: LocalDate
    let showsCancelled: Bool

    @Query private var occurrences: [ScheduledWorkout]

    init(day: LocalDate, showsCancelled: Bool) {
        self.day = day
        self.showsCancelled = showsCancelled
        let key = day.dayKey
        _occurrences = Query(filter: #Predicate<ScheduledWorkout> { $0.dayKey == key })
    }

    var body: some View {
        DaySection(
            day: day, occurrences: visibleOccurrences(occurrences, showsCancelled: showsCancelled)
        )
        .onChange(of: day) { announceSelection() }
    }

    /// `UICalendarView` reads only the date of a day to VoiceOver, not its markers. After
    /// choosing a day, VoiceOver users hear what is planned on it without having to find
    /// the list below the calendar.
    private func announceSelection() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let visible = visibleOccurrences(occurrences, showsCancelled: false)
        let workouts = visible.count { $0.kind != .rest }
        let message: String =
            if workouts > 0 {
                String(localized: "\(workouts) workouts planned")
            } else if visible.contains(where: { $0.kind == .rest }) {
                String(localized: "Rest Day")
            } else {
                String(localized: "Nothing planned")
            }
        AccessibilityNotification.Announcement(message).post()
    }
}

// The sample data exists only in Debug builds (SampleWorkouts.swift).
#if DEBUG
    #Preview(traits: .sampleData) {
        CalendarView()
    }
#endif
