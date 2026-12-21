import SwiftUI

/// How an activity looks wherever it appears: the workout library now, and the
/// training planner, Today, and History later.
///
/// Color supports the icon and the activity's name; it never replaces them. These are
/// adaptive system colors, which have their own light, dark, and increased-contrast
/// variants. They are presentation only: the domain type and the store know nothing
/// about them.
extension ActivityKind {
    var systemImage: String {
        switch self {
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .strength: "figure.strengthtraining.traditional"
        case .custom: "figure.mixed.cardio"
        }
    }

    var color: Color {
        switch self {
        case .running: .green
        case .cycling: .blue
        case .strength: .orange
        case .custom: .purple
        }
    }
}
