import SwiftData
import SwiftUI

/// What saving a plan draft would do to the schedule, computed without writing
/// anything (`TrainingPlan.preview`). Saving computes it again against the store as it
/// is then, so the result matches unless something changed in between.
struct PlanPreviewView: View {
    let draft: PlanDraft
    let plan: TrainingPlan?

    @Environment(\.today) private var today
    @Environment(\.modelContext) private var modelContext

    /// How many weeks of upcoming workouts are listed.
    private let listedWeeks = 4

    var body: some View {
        List {
            switch Result(catching: {
                try TrainingPlan.preview(draft, of: plan, today: today, in: modelContext)
            }) {
            case .success(let preview):
                PlanImpactSection(preview: preview, isNewPlan: plan == nil)
                upcoming(preview)
            case .failure:
                Text("The preview isn’t available. Saving still checks the plan.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func upcoming(_ preview: PlanPreview) -> some View {
        let last = today.adding(days: listedWeeks * 7 - 1) ?? today
        let days = Dictionary(grouping: preview.desired.filter { $0.day <= last }, by: \.day)
        if days.isEmpty {
            Section {
                Text("Nothing scheduled in the next \(listedWeeks) weeks.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(days.keys.sorted(), id: \.self) { day in
                Section {
                    ForEach(days[day] ?? [], id: \.key) { occurrence in
                        PreviewRow(occurrence: occurrence)
                    }
                } header: {
                    DayHeader(day: day, isToday: day == today)
                }
            }
        }
    }
}

/// One planned occurrence in the preview.
private struct PreviewRow: View {
    let occurrence: DesiredOccurrence

    @Query private var templates: [WorkoutTemplate]

    var body: some View {
        if occurrence.kind == .rest {
            Label("Rest Day", systemImage: "moon.zzz")
        } else {
            let template = templates.first { $0.id == occurrence.templateID }
            let snapshot = try? template?.snapshot()
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: template?.name ?? "")
                    if let time = occurrence.time {
                        Text(verbatim: time.formatted(on: occurrence.day))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if snapshot == nil {
                        Label("Can’t read this workout", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                }
            } icon: {
                Image(systemName: snapshot?.activity.systemImage ?? "questionmark.circle")
                    .foregroundStyle(snapshot?.activity.color ?? .secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// What a plan change does to the schedule: how many workouts are added, changed, and
/// removed, which ones stay because the user changed them, and which cannot be
/// scheduled.
struct PlanImpactSection: View {
    let preview: PlanPreview
    var isNewPlan = false

    var body: some View {
        let summary = preview.summary
        Section {
            if summary.created == 0, summary.updated == 0, summary.removed == 0 {
                Text("The schedule doesn’t change.")
            }
            if summary.created > 0 {
                Label("\(summary.created) scheduled", systemImage: "plus.circle")
            }
            if summary.updated > 0 {
                Label("\(summary.updated) updated", systemImage: "arrow.triangle.2.circlepath")
            }
            if summary.removed > 0 {
                Label("\(summary.removed) removed", systemImage: "minus.circle")
            }
        } header: {
            Text("From Today On")
        } footer: {
            if !isNewPlan {
                Text("Past days, recorded workouts, and days you changed by hand stay as they are.")
            }
        }
        .accessibilityIdentifier("plan-impact")
        if !preview.keptChangedByUser.isEmpty {
            KeptOccurrencesSection(ids: preview.keptChangedByUser)
        }
        if !summary.unresolved.isEmpty {
            UnresolvedSection(unresolved: summary.unresolved)
        }
    }
}

/// Occurrences that stay on the schedule as the user left them.
struct KeptOccurrencesSection: View {
    let ids: [UUID]

    @Query private var occurrences: [ScheduledWorkout]
    @Environment(\.today) private var today

    init(ids: [UUID]) {
        self.ids = ids
        let wanted = ids
        _occurrences = Query(filter: #Predicate { wanted.contains($0.id) })
    }

    var body: some View {
        Section {
            ForEach(
                occurrences.sorted { ($0.dayKey, $0.dayOrderKey) < ($1.dayKey, $1.dayOrderKey) }
            ) { occurrence in
                VStack(alignment: .leading, spacing: 2) {
                    if let day = occurrence.day {
                        Text(verbatim: day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ScheduledWorkoutRow(occurrence: occurrence, today: today)
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Stay Scheduled (\(ids.count))")
        } footer: {
            Text("You changed these workouts by hand, so the plan leaves them as they are.")
        }
        .accessibilityIdentifier("plan-kept")
    }
}

/// Occurrences the plan asks for but that cannot be scheduled.
struct UnresolvedSection: View {
    let unresolved: [UnresolvedOccurrence]

    @Query private var templates: [WorkoutTemplate]

    var body: some View {
        Section {
            ForEach(Array(names.enumerated()), id: \.offset) { _, entry in
                Label {
                    Text("\(entry.count) × “\(entry.name)”")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
        } header: {
            Text("Can’t Be Scheduled (\(unresolved.count))")
        } footer: {
            Text(
                "These workouts can’t be read by this version of Kinetfold, so they are not scheduled. Nothing already scheduled is changed. They are scheduled once the workout can be read again, or choose another workout in the plan."
            )
        }
        .accessibilityIdentifier("plan-unresolved")
    }

    /// The unreadable workouts and how many occurrences each one is missing.
    private var names: [(name: String, count: Int)] {
        var counts: [UUID: Int] = [:]
        for occurrence in unresolved {
            switch occurrence.reason {
            case .unreadableTemplate(let id): counts[id, default: 0] += 1
            }
        }
        return counts.map { id, count in
            (
                templates.first { $0.id == id }?.name ?? String(localized: "Unreadable Workout"),
                count
            )
        }.sorted { $0.name < $1.name }
    }
}
