import Foundation
import Testing

@testable import Kinetfold

struct WorkoutLibraryTests {
    private let german = Locale(identifier: "de_DE")
    private let english = Locale(identifier: "en_US")

    @Test func searchIgnoresCaseDiacriticsAndSurroundingSpace() {
        let filter = LibraryFilter(searchText: " lauf ")
        #expect(filter.matches(name: "Dauerlauf", activityRaw: "running", locale: german))
        #expect(filter.matches(name: "LAUF-ABC", activityRaw: "running", locale: german))
        #expect(!filter.matches(name: "Radfahren", activityRaw: "cycling", locale: german))
        #expect(
            LibraryFilter(searchText: "uber").matches(
                name: "Über-Training", activityRaw: "custom", locale: german))
        #expect(LibraryFilter().matches(name: "anything", activityRaw: "x", locale: german))
    }

    @Test func activityFilterCombinesWithSearch() {
        let filter = LibraryFilter(searchText: "zone", activity: .cycling)
        #expect(filter.isActive)
        #expect(filter.matches(name: "Zone 2 Ride", activityRaw: "cycling", locale: english))
        #expect(!filter.matches(name: "Zone 2 Run", activityRaw: "running", locale: english))
        #expect(!LibraryFilter(searchText: "  ").isActive)
    }

    @Test func sortsByNameNaturallyAndDeterministically() {
        let early = Date(timeIntervalSinceReferenceDate: 0)
        let late = Date(timeIntervalSinceReferenceDate: 100)
        let keys = [
            LibrarySortKey(name: "Run 10", createdAt: early, id: Fixture.id(1)),
            LibrarySortKey(name: "run 2", createdAt: early, id: Fixture.id(2)),
            LibrarySortKey(name: "Ärmel", createdAt: early, id: Fixture.id(3)),
            LibrarySortKey(name: "Zug", createdAt: early, id: Fixture.id(4)),
            // Same name: the older one first, then by ID.
            LibrarySortKey(name: "Same", createdAt: late, id: Fixture.id(5)),
            LibrarySortKey(name: "Same", createdAt: early, id: Fixture.id(7)),
            LibrarySortKey(name: "Same", createdAt: early, id: Fixture.id(6)),
        ]
        let sorted = keys.shuffled().sorted {
            LibrarySortKey.areInIncreasingOrder($0, $1, locale: german)
        }
        #expect(sorted.map(\.id) == [3, 2, 1, 6, 7, 5, 4].map(Fixture.id))
    }
}
