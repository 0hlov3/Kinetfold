import SwiftData
import SwiftUI

/// The application shell: one tab per top-level section, each with its own
/// navigation stack.
///
/// It also keeps the current day: it puts `today` into the environment for every tab,
/// follows day changes, and reconciles the active plans at launch and on every new day.
struct RootView: View {
    let currentDay: CurrentDay

    /// `@SceneStorage` persists a small value per scene (window), so the selected tab
    /// survives the app being terminated in the background and restored by the system.
    @SceneStorage("selectedTab") private var selectedTab: AppTab = .today
    @State private var planUpdateProblem: PlanUpdateProblem?

    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: tab) {
                    content(for: tab)
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                }
            }
        }
        // Reading `currentDay.today` here makes SwiftUI observe it: when it changes,
        // the environment value changes for every view below.
        .environment(\.today, currentDay.today)
        .task { await currentDay.followDayChanges() }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.significantTimeChangeNotification)
        ) { _ in
            currentDay.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            currentDay.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { currentDay.refresh() }
        }
        // `initial: true` also runs it once at launch, which covers a launch after days
        // without opening the app.
        .onChange(of: currentDay.today, initial: true) { _, today in
            reconcilePlans(today: today)
        }
        .alert(
            "Some Plans Couldn’t Be Updated", isPresented: .present($planUpdateProblem),
            presenting: planUpdateProblem
        ) { _ in
            Button("Try Again") { reconcilePlans(today: currentDay.today) }
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .today: TodayView()
        case .calendar: CalendarView()
        case .workouts: WorkoutsView()
        case .history: HistoryView()
        }
    }

    /// Brings every active plan's schedule up to date for `today`. Failures are shown,
    /// but do not stop the app: each plan keeps its stored schedule.
    private func reconcilePlans(today: LocalDate) {
        do {
            let result = try TrainingPlan.reconcileActivePlans(
                today: today, now: currentDay.now, in: modelContext)
            planUpdateProblem =
                result.failures.isEmpty
                ? nil : PlanUpdateProblem(planNames: result.failures.map(\.planName))
        } catch {
            planUpdateProblem = PlanUpdateProblem(planNames: [])
        }
    }
}

/// Plans whose schedule could not be brought up to date.
private struct PlanUpdateProblem {
    let planNames: [String]

    var message: String {
        if planNames.isEmpty {
            return String(
                localized:
                    "Kinetfold couldn’t update your training plans. Your scheduled workouts are unchanged."
            )
        }
        let names = planNames.map { "“\($0)”" }.formatted(.list(type: .and))
        return String(
            localized:
                "Kinetfold couldn’t update the schedule of \(names). Scheduled workouts are unchanged."
        )
    }
}

#Preview {
    RootView(currentDay: CurrentDay())
}
