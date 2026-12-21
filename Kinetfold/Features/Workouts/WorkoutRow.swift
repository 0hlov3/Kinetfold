import SwiftUI

/// A workout in the library: its name, activity, and a summary of its content.
struct WorkoutRow: View {
    let template: WorkoutTemplate

    var body: some View {
        // Decoding is cheap for a single workout. If the content cannot be read, the row
        // says so instead of showing defaults.
        let snapshot = try? template.snapshot()
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: template.name)
                    .font(.body)
                if let snapshot {
                    Text(verbatim: "\(snapshot.activityName) · \(snapshot.summaryText)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Label("Can’t read this workout", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }
        } icon: {
            Image(systemName: template.activity?.systemImage ?? "questionmark.circle")
                .foregroundStyle(.tint)
        }
        .accessibilityElement(children: .combine)
    }
}
