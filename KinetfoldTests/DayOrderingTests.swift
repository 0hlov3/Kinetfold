import Foundation
import Testing

@testable import Kinetfold

/// Spaced order values within a day, without a store.
struct DayOrderingTests {
    private typealias Item = DayOrdering.Item

    /// Applies `changes` and returns the IDs in display order (by value, then position
    /// before the move, as `DayOrderKey` would order equal values by creation).
    private func apply(_ changes: [UUID: Int], to items: [Item]) -> [Item] {
        items.enumerated().map { index, item in
            (index, Item(id: item.id, orderInDay: changes[item.id] ?? item.orderInDay))
        }
        .sorted { ($0.1.orderInDay, $0.0) < ($1.1.orderInDay, $1.0) }
        .map(\.1)
    }

    @Test func newOccurrencesGoAfterTheLast() {
        #expect(DayOrdering.after([]) == 0)
        #expect(DayOrdering.after([0, 1024]) == 2048)
        #expect(DayOrdering.after([3, 1]) == 1027)
    }

    @Test func aMoveChangesOnlyTheMovedOccurrence() {
        let items = (1...3).map { Item(id: Fixture.id($0), orderInDay: ($0 - 1) * 1024) }
        // To the middle: the midpoint of its new neighbors.
        #expect(
            DayOrdering.move(Fixture.id(3), toPosition: 1, in: items) == [Fixture.id(3): 512])
        // To the top and the bottom: one step beyond.
        #expect(
            DayOrdering.move(Fixture.id(3), toPosition: 0, in: items) == [Fixture.id(3): -1024])
        #expect(
            DayOrdering.move(Fixture.id(1), toPosition: 2, in: items) == [Fixture.id(1): 3072])
        // Positions past the end are the end; the current position is no move.
        #expect(
            DayOrdering.move(Fixture.id(1), toPosition: 9, in: items) == [Fixture.id(1): 3072])
        #expect(DayOrdering.move(Fixture.id(2), toPosition: 1, in: items).isEmpty)
        #expect(DayOrdering.move(Fixture.id(9), toPosition: 0, in: items).isEmpty)
    }

    /// Moving into the same gap again and again halves it each time. When no integer is
    /// left, the day is renumbered in its new order, and the order is always right.
    @Test func repeatedMovesIntoOneGapRenumberTheDayWhenNeeded() {
        var items = (0..<14).map { Item(id: Fixture.id($0), orderInDay: $0 * 1024) }
        var expected = items.map(\.id)
        var renumbered = 0
        for _ in 0..<12 {
            let last = items[items.count - 1].id
            let changes = DayOrdering.move(last, toPosition: 1, in: items)
            if changes.count > 1 { renumbered += 1 }
            #expect(changes[last] != nil)
            items = apply(changes, to: items)
            expected.removeLast()
            expected.insert(last, at: 1)
            #expect(items.map(\.id) == expected)
            #expect(Set(items.map(\.orderInDay)).count == items.count)
        }
        // 1024 halves ten times before no integer is left.
        #expect(renumbered == 1)
    }

    /// Two plans' first workouts have the same value. Moving a workout between them
    /// renumbers the day, which turns the displayed order into values.
    @Test func movingBetweenEqualValuesRenumbers() {
        let items = [
            Item(id: Fixture.id(1), orderInDay: 0), Item(id: Fixture.id(2), orderInDay: 0),
            Item(id: Fixture.id(3), orderInDay: 1024),
        ]
        let changes = DayOrdering.move(Fixture.id(3), toPosition: 1, in: items)
        #expect(changes == [Fixture.id(2): 2048, Fixture.id(3): 1024])
        #expect(
            apply(changes, to: items).map(\.id) == [Fixture.id(1), Fixture.id(3), Fixture.id(2)])
    }

    // MARK: Slot orders

    @Test func valuesInSlotOrderAreKept() {
        #expect(
            DayOrdering.slotOrders(existing: [0, 1, 2], fallback: [0, 1024, 2048]) == [0, 1, 2])
        #expect(
            DayOrdering.slotOrders(existing: [-512, 4096], fallback: [0, 1024]) == [-512, 4096])
    }

    /// The user reordered the slots: the values the occurrences already have are handed
    /// out again in the new order.
    @Test func reorderedSlotsSwapTheirValues() {
        #expect(
            DayOrdering.slotOrders(existing: [2048, 0, 1024], fallback: [0, 1024, 2048]) == [
                0, 1024, 2048,
            ])
    }

    @Test func newOccurrencesFitBetweenTheirNeighbors() {
        #expect(
            DayOrdering.slotOrders(existing: [0, nil, 1024], fallback: [0, 1024, 2048]) == [
                0, 512, 1024,
            ])
        #expect(DayOrdering.slotOrders(existing: [nil, 0], fallback: [0, 1024]) == [-1024, 0])
        #expect(DayOrdering.slotOrders(existing: [0, nil], fallback: [0, 1024]) == [0, 1024])
        #expect(DayOrdering.slotOrders(existing: [nil, nil], fallback: [0, 1024]) == [0, 1024])
    }

    @Test func withoutRoomTheSlotsOwnValuesAreUsed() {
        #expect(
            DayOrdering.slotOrders(existing: [0, nil, 1], fallback: [0, 1024, 2048]) == [
                0, 1024, 2048,
            ])
        #expect(DayOrdering.slotOrders(existing: [5, 5], fallback: [0, 1024]) == [0, 1024])
    }
}
