import SwiftUI

/// Shows completed workouts and progress over time.
struct HistoryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No Training History", systemImage: "chart.line.uptrend.xyaxis")
            } description: {
                Text("Completed workouts will appear here.")
            }
            .navigationTitle("History")
        }
    }
}

#Preview {
    HistoryView()
}
