import SwiftData
import SwiftUI

/// Creates or edits a training plan: its name, period, the weeks it repeats, and the
/// workouts and rest days of each weekday.
///
/// The editor works on a `PlanDraft`, a plain copy. Nothing is stored until Save, which
/// writes the plan and updates its schedule in one transaction (`TrainingPlan.save`);
/// Cancel drops the copy. The preview shows what saving would do to the schedule.
///
/// This edits the *pattern*. Workouts on single days are changed from the calendar, and
/// changes made there stay when the pattern changes.
struct PlanEditor: View {
    /// The plan to edit, or `nil` for a new plan.
    let plan: TrainingPlan?

    @State private var draft: PlanDraft
    private let original: PlanDraft
    /// The templates the stored entries use, by entry ID; they may stay even if they
    /// are archived or cannot be read.
    private let storedTemplateIDs: [UUID: UUID]

    @State private var week = 0
    @State private var editingSlot: UUID?
    @State private var showsIssues = false
    @State private var confirmsDiscard = false
    @State private var error: SaveError?
    @State private var unresolvedAfterSave: Int?

    @Query private var templates: [WorkoutTemplate]
    @Environment(\.today) private var today
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    init(plan: TrainingPlan?, today: LocalDate) {
        self.plan = plan
        let draft =
            plan.flatMap(PlanDraft.init)
            ?? PlanDraft.newPlan(
                today: today, weekStart: ISOWeekday(firstWeekdayOf: .autoupdatingCurrent))
        original = draft
        _draft = State(initialValue: draft)
        storedTemplateIDs = Dictionary(
            (plan?.entries ?? []).compactMap { entry in entry.template.map { (entry.id, $0.id) } },
            uniquingKeysWith: { first, _ in first })
    }

    private var hasChanges: Bool { draft != original }

    private var templateStates: [UUID: PlanDraft.TemplateState] {
        Dictionary(
            templates.map { ($0.id, (try? $0.snapshot()) == nil ? .unreadable : .readable) },
            uniquingKeysWith: { first, _ in first })
    }

    private var issues: [PlanDraft.Issue] {
        draft.validate(templates: templateStates, storedTemplateIDs: storedTemplateIDs)
    }

    var body: some View {
        NavigationStack {
            Form {
                if showsIssues, !issues.isEmpty { issuesSection }
                detailsSection
                periodSection
                cycleSection
                ForEach(draft.weekStart.week, id: \.self) { weekday in
                    daySection(weekday)
                }
                Section {
                    NavigationLink {
                        PlanPreviewView(draft: draft, plan: plan)
                    } label: {
                        Label("Preview Schedule", systemImage: "calendar.badge.clock")
                    }
                    .disabled(!issues.isEmpty)
                    .accessibilityIdentifier("plan-preview")
                } footer: {
                    Text("See which workouts saving adds, changes, or removes.")
                }
            }
            .navigationTitle(plan == nil ? Text("New Training Plan") : Text("Edit Plan"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $editingSlot) { id in
                SlotEditor(slot: slotBinding(id), keeping: storedTemplateIDs[id]) {
                    draft.removeSlot(id: id)
                    editingSlot = nil
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        if hasChanges { confirmsDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog(
                        "Discard your changes?", isPresented: $confirmsDiscard,
                        titleVisibility: .visible
                    ) {
                        Button("Discard Changes", role: .destructive) { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(plan != nil && !hasChanges)
                        .accessibilityIdentifier("plan-save")
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .alert(
                "Could Not Save", isPresented: .present($error), presenting: error
            ) { _ in
                Button("OK") {}
            } message: { error in
                Text(WorkoutErrorText.message(for: error.error))
            }
            .alert(
                "Some Workouts Aren’t Scheduled", isPresented: .present($unresolvedAfterSave),
                presenting: unresolvedAfterSave
            ) { _ in
                Button("OK") { dismiss() }
            } message: { count in
                Text(
                    "The plan is saved, but \(count) workouts can’t be scheduled because their workout can’t be read. The plan shows which ones."
                )
            }
        }
    }

    // MARK: Sections

    private var issuesSection: some View {
        Section {
            ForEach(issueMessages, id: \.self) { message in
                Label {
                    Text(verbatim: message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
        } header: {
            Text("Before You Can Save")
        }
        .accessibilityIdentifier("plan-issues")
    }

    /// One line per kind of problem, in the order found.
    private var issueMessages: [String] {
        var seen = Set<String>()
        return issues.map { String(localized: PlanText.message(for: $0)) }
            .filter { seen.insert($0).inserted }
    }

    private var detailsSection: some View {
        Section {
            TextField("Name", text: $draft.name)
                .accessibilityIdentifier("plan-name")
            TextField("Notes", text: $draft.notes, axis: .vertical)
                .lineLimit(1...5)
        }
    }

    private var periodSection: some View {
        Section {
            DatePicker(
                "First Day", selection: $draft.startDay.asDate, in: LocalDate.schedulingRange,
                displayedComponents: .date)
            DatePicker(
                "Last Day", selection: $draft.endDay.asDate, in: lastDayRange,
                displayedComponents: .date)
        } footer: {
            let weeks = (draft.startDay.days(until: draft.endDay) + 1 + 6) / 7
            if draft.endDay >= draft.startDay {
                Text("\(weeks) weeks. Workouts before today are not changed.")
            }
        }
    }

    private var lastDayRange: ClosedRange<Date> {
        let start = draft.startDay
        let end =
            start.adding(days: PlanPattern.maximumLengthInDays - 1) ?? start
        return start.startOfDay(
            in: .autoupdatingCurrent)...end.startOfDay(
                in: .autoupdatingCurrent)
    }

    private var cycleSection: some View {
        Section {
            Stepper(value: cycleLength, in: PlanPattern.cycleLengthInWeeks) {
                Text(
                    draft.cycleLengthInWeeks == 1
                        ? "Every Week" : "\(draft.cycleLengthInWeeks)-Week Cycle")
            }
            .accessibilityIdentifier("plan-cycle")
            Picker("Weeks Start On", selection: $draft.weekStart) {
                ForEach(ISOWeekday.monday.week, id: \.self) { weekday in
                    Text(verbatim: weekday.name(in: locale)).tag(weekday)
                }
            }
            if draft.cycleLengthInWeeks > 1 {
                Picker("Week", selection: $week) {
                    ForEach(0..<draft.cycleLengthInWeeks, id: \.self) { index in
                        Text("Week \(index + 1)").tag(index)
                    }
                }
                .accessibilityIdentifier("plan-week")
            }
        } header: {
            Text("Repeats")
        } footer: {
            if draft.cycleLengthInWeeks == 1 {
                Text("The same week repeats until the last day.")
            } else {
                Text(
                    "Weeks 1 to \(draft.cycleLengthInWeeks) repeat in turn, starting with week 1 in the first week. The week start belongs to the plan and does not change with your region."
                )
            }
        }
    }

    /// The cycle length. Shortening it removes the slots of the weeks that no longer
    /// exist, from the draft only.
    private var cycleLength: Binding<Int> {
        Binding {
            draft.cycleLengthInWeeks
        } set: { length in
            draft.setCycleLength(length)
            week = min(week, draft.cycleLengthInWeeks - 1)
        }
    }

    private func daySection(_ weekday: ISOWeekday) -> some View {
        let slots = draft.slots(weekIndex: week, weekday: weekday)
        return Section {
            ForEach(Array(slots.enumerated()), id: \.element.id) { index, slot in
                Button {
                    editingSlot = slot.id
                } label: {
                    SlotRow(slot: slot, templates: templates)
                        .problemBadge(hasProblem(slot))
                }
                .foregroundStyle(.primary)
                .accessibilityIdentifier("plan-slot")
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        draft.removeSlot(id: slot.id)
                    }
                }
                .rowActions(rowActions(for: slot, at: index, of: slots.count))
            }
            Menu {
                Button("Workout", systemImage: "figure.run") {
                    let slot = PlanDraft.Slot(
                        id: UUID(), kind: .workout, weekIndex: week, weekday: weekday, time: nil,
                        templateID: nil)
                    draft.append(slot)
                    editingSlot = slot.id
                }
                Button("Rest Day", systemImage: "moon.zzz") {
                    draft.append(.rest(weekIndex: week, on: weekday))
                }
                .disabled(slots.contains { $0.kind == .rest })
            } label: {
                Label("Add to \(weekday.name(in: locale))", systemImage: "plus")
            }
            .accessibilityIdentifier("plan-add-\(weekday.rawValue)")
        } header: {
            Text(verbatim: weekday.name(in: locale))
        }
    }

    private func rowActions(for slot: PlanDraft.Slot, at index: Int, of count: Int) -> [RowAction] {
        var actions: [RowAction] = []
        if index > 0 {
            actions.append(.moveUp { draft.moveSlot(id: slot.id, toPositionInDay: index - 1) })
        }
        if index < count - 1 {
            actions.append(.moveDown { draft.moveSlot(id: slot.id, toPositionInDay: index + 1) })
        }
        if count > 1 {
            actions.append(
                RowAction(title: "Sort Day by Time", systemImage: "clock") {
                    draft.sortByTime(weekIndex: slot.weekIndex, weekday: slot.weekday)
                })
        }
        actions.append(.delete { draft.removeSlot(id: slot.id) })
        return actions
    }

    private func hasProblem(_ slot: PlanDraft.Slot) -> Bool {
        guard slot.kind == .workout else { return false }
        guard let id = slot.templateID, let state = templateStates[id] else { return true }
        return state == .unreadable && storedTemplateIDs[slot.id] != id
    }

    private func slotBinding(_ id: UUID) -> Binding<PlanDraft.Slot> {
        Binding {
            draft.slots.first { $0.id == id }
                ?? .rest(on: .monday, id: id)
        } set: { slot in
            if let index = draft.slots.firstIndex(where: { $0.id == id }) {
                draft.slots[index] = slot
            }
        }
    }

    // MARK: Saving

    private func save() {
        guard issues.isEmpty else {
            withAnimation { showsIssues = true }
            return
        }
        do {
            let result = try TrainingPlan.save(
                draft, to: plan, today: today, now: .now, in: modelContext)
            if result.summary.unresolved.isEmpty {
                dismiss()
            } else {
                unresolvedAfterSave = result.summary.unresolved.count
            }
        } catch {
            self.error = SaveError(error: error)
        }
    }
}

/// One entry of a plan day: its workout and time, or a rest day.
struct SlotRow: View {
    let slot: PlanDraft.Slot
    let templates: [WorkoutTemplate]

    var body: some View {
        let template = templates.first { $0.id == slot.templateID }
        let snapshot = try? template?.snapshot()
        if slot.kind == .rest {
            Label("Rest Day", systemImage: "moon.zzz")
        } else {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    if let template {
                        Text(verbatim: template.name)
                    } else {
                        Text("Choose a Workout").foregroundStyle(.secondary)
                    }
                    if let time = slot.time {
                        Text(
                            verbatim: time.formatted(on: LocalDate(.now, in: .autoupdatingCurrent))
                        )
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if template != nil, snapshot == nil {
                        Label("Can’t read this workout", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                }
            } icon: {
                if let snapshot {
                    Image(systemName: snapshot.activity.systemImage)
                        .foregroundStyle(snapshot.activity.color)
                } else {
                    Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The workout and time of one plan entry.
private struct SlotEditor: View {
    @Binding var slot: PlanDraft.Slot
    /// The workout the stored entry uses, which it may keep.
    let keeping: UUID?
    let delete: () -> Void

    var body: some View {
        Form {
            if slot.kind == .workout {
                Section {
                    WorkoutPicker(selection: $slot.templateID, keeping: keeping)
                } footer: {
                    Text(
                        "Every occurrence of this entry gets a copy of the workout. Days you changed by hand keep their changes."
                    )
                }
                Section {
                    Toggle("Time", isOn: hasTime.animation())
                        .accessibilityIdentifier("slot-has-time")
                    if let time = slot.time {
                        DatePicker(
                            "Start Time",
                            selection: Binding {
                                time
                            } set: {
                                slot.time = $0
                            }
                            .asDate(on: LocalDate(.now, in: .autoupdatingCurrent)),
                            displayedComponents: .hourAndMinute)
                    }
                }
            } else {
                Section {
                    Label("Rest Day", systemImage: "moon.zzz")
                } footer: {
                    Text("A rest day only marks the day. Workouts on it stay scheduled.")
                }
            }
            Section {
                Button("Remove from Plan", role: .destructive, action: delete)
            }
        }
        .navigationTitle(slot.kind == .rest ? Text("Rest Day") : Text("Workout"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var hasTime: Binding<Bool> {
        Binding {
            slot.time != nil
        } set: { on in
            slot.time = on ? LocalTime(hour: 18, minute: 0) : nil
        }
    }
}
