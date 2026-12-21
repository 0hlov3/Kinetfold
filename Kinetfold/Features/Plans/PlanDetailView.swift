import SwiftData
import SwiftUI

/// One training plan: its period and weekly pattern, what is wrong with its schedule,
/// and its lifecycle (edit, end, archive, restore, delete).
///
/// Everything here is about the *pattern*. Single days are changed from the calendar.
struct PlanDetailView: View {
    let planID: UUID

    @Query private var plans: [TrainingPlan]

    init(planID: UUID) {
        self.planID = planID
        _plans = Query(filter: #Predicate { $0.id == planID })
    }

    var body: some View {
        if let plan = plans.first {
            PlanDetailContent(plan: plan)
        } else {
            ContentUnavailableView(
                "Plan Not Found", systemImage: "calendar",
                description: Text("This plan was deleted."))
        }
    }
}

private struct PlanDetailContent: View {
    let plan: TrainingPlan

    @State private var edits = false
    @State private var change: PlanChange?
    @State private var confirmsDelete = false
    @State private var error: SaveError?
    @State private var notice: LocalizedStringResource?

    @Environment(\.today) private var today
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    private var phase: PlanPhase? { plan.phase(today: today) }

    /// The schedule as reconciliation sees it today, for the warnings.
    private var current: PlanPreview? {
        guard let pattern = plan.pattern else { return nil }
        return plan.currentPreview(
            desired: plan.isArchived ? [] : pattern.occurrences(from: today), today: today,
            templates: plan.templatesByID)
    }

    var body: some View {
        List {
            overview
            warnings
            pattern
            actions
        }
        .navigationTitle(Text(verbatim: plan.name))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { edits = true }
                    .disabled(plan.pattern == nil)
                    .accessibilityIdentifier("plan-edit")
            }
        }
        .sheet(isPresented: $edits) {
            PlanEditor(plan: plan, today: today)
        }
        .sheet(item: $change) { change in
            PlanChangeSheet(plan: plan, change: change) { summary in
                if !summary.unresolved.isEmpty {
                    notice =
                        "Some workouts can’t be scheduled because their workout can’t be read. The plan shows which ones."
                }
            }
        }
        .confirmationDialog(
            Text("Delete “\(plan.name)”?"), isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button("Delete Plan", role: .destructive, action: delete)
                .accessibilityIdentifier("confirm-delete-plan")
        } message: {
            Text(
                "All \(plan.scheduledWorkouts?.count ?? 0) of its scheduled workouts disappear from the calendar, past ones included. Workouts you recorded stay in your history. To keep the plan’s days, archive it instead."
            )
        }
        .alert("Could Not Change the Plan", isPresented: .present($error), presenting: error) { _ in
            Button("OK") {}
        } message: { error in
            Text(WorkoutErrorText.message(for: error.error))
        }
        .alert(
            "Plan Updated", isPresented: .present($notice), presenting: notice
        ) { _ in
            Button("OK") {}
        } message: { notice in
            Text(notice)
        }
    }

    // MARK: Sections

    private var overview: some View {
        Section {
            if plan.isArchived {
                LabeledContent("Status") { Text("Archived") }
            } else if let phase {
                LabeledContent("Status") { Text(phase.title) }
            }
            if let start = plan.startDay, let end = plan.endDay {
                LabeledContent("Period") { Text(verbatim: PlanText.period(start, end)) }
            }
            LabeledContent("Repeats") {
                if plan.cycleLengthInWeeks <= 1 {
                    Text("Every Week")
                } else {
                    Text("\(plan.cycleLengthInWeeks)-Week Cycle")
                }
            }
            if let weekStart = plan.weekStart {
                LabeledContent("Weeks Start On") { Text(verbatim: weekStart.name(in: locale)) }
            }
            if !plan.notes.isEmpty {
                Text(verbatim: plan.notes)
            }
        }
    }

    @ViewBuilder
    private var warnings: some View {
        if plan.pattern == nil {
            Section {
                Label(
                    "This plan was saved by a newer version of Kinetfold. Its scheduled workouts are kept, but the plan can’t be edited.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
            }
        }
        let unreadable = (plan.entries ?? []).compactMap(\.template)
            .filter { (try? $0.snapshot()) == nil }
        if !unreadable.isEmpty {
            Section {
                ForEach(Array(Set(unreadable.map(\.name))).sorted(), id: \.self) { name in
                    Label {
                        Text("“\(name)” can’t be read")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }
            } footer: {
                Text(
                    "Workouts already scheduled from it keep their copy. Edit the plan to choose another workout, or update Kinetfold."
                )
            }
            .accessibilityIdentifier("plan-unreadable")
        }
        if let current, !current.summary.unresolved.isEmpty {
            UnresolvedSection(unresolved: current.summary.unresolved)
        }
    }

    @ViewBuilder
    private var pattern: some View {
        let entries = (plan.entries ?? []).filter(\.isReadable)
        let weeks = max(1, plan.cycleLengthInWeeks)
        ForEach(0..<weeks, id: \.self) { week in
            Section {
                let days = (plan.weekStart ?? .monday).week.compactMap { weekday in
                    let slots = entries.filter {
                        $0.weekIndex == week && $0.isoWeekday == weekday.rawValue
                    }
                    .sorted {
                        ($0.orderInDay, $0.id.uuidString) < ($1.orderInDay, $1.id.uuidString)
                    }
                    return slots.isEmpty ? nil : (weekday, slots)
                }
                if days.isEmpty {
                    Text("Nothing planned").foregroundStyle(.secondary)
                }
                ForEach(days, id: \.0) { weekday, slots in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: weekday.name(in: locale))
                            .font(.subheadline).foregroundStyle(.secondary)
                        ForEach(slots) { entry in
                            EntryLine(entry: entry)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                if weeks > 1 { Text("Week \(week + 1)") } else { Text("Every Week") }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Section {
            if plan.isArchived {
                Button("Restore Plan", systemImage: "arrow.uturn.backward", action: restore)
                    .accessibilityIdentifier("plan-restore")
            } else {
                if phase == .current {
                    Button("End Plan…", systemImage: "stop.circle") { change = .end }
                        .accessibilityIdentifier("plan-end")
                }
                if phase?.allowsArchiving == true {
                    Button("Archive Plan…", systemImage: "archivebox") { change = .archive }
                        .accessibilityIdentifier("plan-archive")
                }
            }
            Button("Delete Plan…", systemImage: "trash", role: .destructive) {
                confirmsDelete = true
            }
            .accessibilityIdentifier("plan-delete")
        } footer: {
            if plan.isArchived {
                Text("Restoring schedules the plan’s workouts again from today on.")
            } else if phase == .current {
                Text(
                    "End a plan to stop it early; afterwards you can archive it. Archiving keeps its past days in the calendar."
                )
            } else {
                Text("Archiving keeps the plan’s past days in the calendar and stops scheduling.")
            }
        }
    }

    // MARK: Actions

    private func restore() {
        do {
            let summary = try plan.restore(today: today, now: .now, in: modelContext)
            if !summary.unresolved.isEmpty {
                notice =
                    "Some workouts can’t be scheduled because their workout can’t be read. The plan shows which ones."
            }
        } catch {
            self.error = SaveError(error: error)
        }
    }

    private func delete() {
        do {
            try plan.delete(in: modelContext)
            dismiss()
        } catch {
            self.error = SaveError(error: error)
        }
    }
}

/// One entry of the pattern: workout and time, or rest day.
private struct EntryLine: View {
    let entry: PlanEntry

    var body: some View {
        if entry.kindRaw == OccurrenceKind.rest.rawValue {
            RestDayLabel()
        } else {
            let snapshot = try? entry.template?.snapshot()
            Label {
                HStack {
                    Text(verbatim: entry.template?.name ?? String(localized: "Unreadable Workout"))
                    if let time = entry.minuteOfDay.flatMap(LocalTime.init(minuteOfDay:)) {
                        Spacer()
                        Text(
                            verbatim: time.formatted(on: LocalDate(.now, in: .autoupdatingCurrent))
                        )
                        .foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: snapshot?.activity.systemImage ?? "questionmark.circle")
                    .foregroundStyle(snapshot?.activity.color ?? .secondary)
            }
        }
    }
}

/// Ending or archiving a plan.
enum PlanChange: String, Identifiable {
    case end
    case archive

    var id: Self { self }
}

/// Confirms ending or archiving a plan, and shows what it does to the schedule first:
/// which workouts are removed and which stay because the user changed them.
private struct PlanChangeSheet: View {
    let plan: TrainingPlan
    let change: PlanChange
    let completed: (ReconciliationSummary) -> Void

    @State private var lastDay: LocalDate
    @State private var error: SaveError?

    @Environment(\.today) private var today
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    init(
        plan: TrainingPlan, change: PlanChange, completed: @escaping (ReconciliationSummary) -> Void
    ) {
        self.plan = plan
        self.change = change
        self.completed = completed
        let today = LocalDate(.now, in: .autoupdatingCurrent)
        _lastDay = State(initialValue: max(plan.startDay ?? today, today.adding(days: -1) ?? today))
    }

    private var lastDays: ClosedRange<LocalDate>? {
        guard let start = plan.startDay, let end = plan.endDay else { return nil }
        return PlanPhase.lastDaysForEnding(startDay: start, endDay: end, today: today)
    }

    private var preview: PlanPreview? {
        switch change {
        case .end: plan.endingPreview(lastDay: lastDay, today: today)
        case .archive: plan.archivingPreview(today: today)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if change == .end, let lastDays {
                    Section {
                        DatePicker(
                            "Last Day", selection: $lastDay.asDate,
                            in: lastDays.lowerBound.startOfDay(
                                in: .autoupdatingCurrent)...lastDays
                                .upperBound.startOfDay(in: .autoupdatingCurrent),
                            displayedComponents: .date)
                    } footer: {
                        Text(
                            "The plan’s workouts after this day are removed, unless you changed them."
                        )
                    }
                }
                if let preview {
                    PlanImpactSection(preview: preview)
                } else {
                    Text("This plan can’t be changed this way today.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(change == .end ? Text("End Plan") : Text("Archive Plan"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(change == .end ? "End" : "Archive", action: apply)
                        .disabled(preview == nil)
                        .accessibilityIdentifier("plan-change-confirm")
                }
            }
            .alert("Could Not Change the Plan", isPresented: .present($error), presenting: error) {
                _ in
                Button("OK") {}
            } message: { error in
                Text(WorkoutErrorText.message(for: error.error))
            }
        }
        .onAppear {
            if let lastDays {
                lastDay = min(max(lastDay, lastDays.lowerBound), lastDays.upperBound)
            }
        }
    }

    private func apply() {
        do {
            let summary =
                switch change {
                case .end: try plan.end(lastDay: lastDay, today: today, now: .now, in: modelContext)
                case .archive: try plan.archive(today: today, now: .now, in: modelContext)
                }
            dismiss()
            completed(summary)
        } catch {
            self.error = SaveError(error: error)
        }
    }
}
