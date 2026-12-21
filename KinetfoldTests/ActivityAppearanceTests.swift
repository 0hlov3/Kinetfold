import SwiftUI
import Testing

@testable import Kinetfold

/// Every activity has its own icon and color, so the planner and the library can tell
/// them apart by shape and text as well as by color.
@MainActor
struct ActivityAppearanceTests {
    @Test func colorsFollowTheConvention() {
        #expect(ActivityKind.running.color == .green)
        #expect(ActivityKind.cycling.color == .blue)
        #expect(ActivityKind.strength.color == .orange)
        #expect(ActivityKind.custom.color == .purple)
    }

    @Test func everyActivityHasADistinctColorAndIcon() {
        let kinds = ActivityKind.allCases
        #expect(Set(kinds.map(\.color)).count == kinds.count)
        #expect(Set(kinds.map(\.systemImage)).count == kinds.count)
    }
}
