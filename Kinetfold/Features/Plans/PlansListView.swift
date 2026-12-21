import SwiftData
import SwiftUI

/// Where the plan screens can navigate to.
enum PlanRoute: Hashable {
    case list
    case plan(UUID)
}

extension View {
    /// The plan screens a navigation stack can push.
    func planDestinations() -> some View {
        navigationDestination(for: PlanRoute.self) { route in
            switch route {
            case .list: PlansListView()
            case .plan(let id): PlanDetailView(planID: id)
            }
        }
    }
}

/// Every training plan, grouped by where it stands today: current, upcoming, ended, and
/// archived.
struct PlansListView: View {
    @Query(sort: [SortDescriptor(\TrainingPlan.startDayKey), SortDescriptor(\TrainingPlan.name)])
    private var plans: [TrainingPlan]
    @State private var createsPlan = false

    @Environment(\.today) private var today

    var body: some View {
        List {
            ForEach(groups, id: \.title.key) { group in
                Section {
                    ForEach(group.plans) { plan in
                        NavigationLink(value: PlanRoute.plan(plan.id)) {
                            PlanRow(plan: plan)
                        }
                        .accessibilityIdentifier("plan-row")
                    }
                } header: {
                    Text(group.title)
                }
            }
        }
        .overlay {
            if plans.isEmpty {
                ContentUnavailableView {
                    Label("No Training Plans", systemImage: "calendar.badge.plus")
                } description: {
                    Text(
                        "A training plan schedules workouts that repeat every week or in a cycle of weeks."
                    )
                } actions: {
                    Button("New Training Plan") { createsPlan = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .navigationTitle("Training Plans")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Training Plan", systemImage: "plus") { createsPlan = true }
                    .accessibilityIdentifier("new-plan")
            }
        }
        .sheet(isPresented: $createsPlan) {
            PlanEditor(plan: nil, today: today)
        }
    }

    private var groups: [(title: LocalizedStringResource, plans: [TrainingPlan])] {
        let active = plans.filter { !$0.isArchived }
        let byPhase = Dictionary(grouping: active) { $0.phase(today: today) }
        var result: [(LocalizedStringResource, [TrainingPlan])] = []
        for phase in [PlanPhase.current, .upcoming, .ended] {
            if let plans = byPhase[phase], !plans.isEmpty { result.append((phase.title, plans)) }
        }
        let unreadable = byPhase[nil] ?? []
        if !unreadable.isEmpty { result.append(("Can’t Be Read", unreadable)) }
        let archived = plans.filter(\.isArchived)
        if !archived.isEmpty { result.append(("Archived", archived)) }
        return result
    }
}

/// A plan in a list: its name, period, and cycle.
private struct PlanRow: View {
    let plan: TrainingPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: plan.name)
            if let start = plan.startDay, let end = plan.endDay {
                Text(verbatim: PlanText.period(start, end))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text(PlanText.cycle(plan.cycleLengthInWeeks))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
