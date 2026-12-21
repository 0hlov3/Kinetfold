import SwiftUI

/// Lists reusable workout templates.
struct WorkoutsView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No Workouts", systemImage: "figure.run")
            } description: {
                Text("Reusable workouts for any activity will appear here.")
            }
            .navigationTitle("Workouts")
        }
    }
}

#Preview {
    WorkoutsView()
}
