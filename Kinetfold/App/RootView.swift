import SwiftUI

/// The application shell: one tab per top-level section, each with its own
/// navigation stack.
struct RootView: View {
    /// `@SceneStorage` persists a small value per scene (window), so the selected tab
    /// survives the app being terminated in the background and restored by the system.
    @SceneStorage("selectedTab") private var selectedTab: AppTab = .today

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
    }

    @ViewBuilder
    private func content(for tab: AppTab) -> some View {
        switch tab {
        case .today: TodayView()
        case .plans: PlansView()
        case .workouts: WorkoutsView()
        case .history: HistoryView()
        }
    }
}

#Preview {
    RootView()
}
