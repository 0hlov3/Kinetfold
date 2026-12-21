import SwiftUI

/// Lists the user's training plans.
struct PlansView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("No Training Plans", systemImage: "list.bullet.rectangle")
            } description: {
                Text("Weekly and multi-week training plans you create will appear here.")
            }
            .navigationTitle("Plans")
        }
    }
}

#Preview {
    PlansView()
}
