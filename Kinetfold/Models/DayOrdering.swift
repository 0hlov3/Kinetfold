import Foundation

/// The order of the occurrences within a day, as spaced integers (`orderInDay`).
///
/// Values are spaced by `spacing`, so a workout can move between two others by taking a
/// value between theirs, and nothing else on the day changes. Only when two neighbors'
/// values are adjacent is the day renumbered, keeping its order. Equal values (two plans'
/// first workouts) are ordered by `DayOrderKey`.
///
/// Which occurrences count as changed by the user is not decided here: a move marks only
/// the moved occurrence as rescheduled, and reconciliation compares the relative order
/// of a plan's occurrences, not their values (see `slotOrders`), so renumbering never
/// changes how reconciliation treats the other occurrences.
nonisolated enum DayOrdering {
    static let spacing = 1024

    /// An occurrence of the day, in display order.
    struct Item: Hashable, Sendable {
        var id: UUID
        var orderInDay: Int
    }

    /// The value for an occurrence added after `orders`: one `spacing` after the last,
    /// or 0 on an empty day.
    static func after(_ orders: some Sequence<Int>) -> Int {
        (orders.max() ?? -spacing) + spacing
    }

    /// The new `orderInDay` values that move `id` to `position` (0 is first) among
    /// `items`, which are in display order.
    ///
    /// Usually only the moved occurrence changes: it takes the midpoint of its new
    /// neighbors, or one `spacing` before the first or after the last. When the
    /// neighbors' values leave no integer between them (equal values, or about ten moves
    /// into the same gap), the whole day is renumbered `0, spacing, 2 × spacing, …` in
    /// its new order. Returns only the values that change; empty if nothing moves.
    static func move(_ id: UUID, toPosition position: Int, in items: [Item]) -> [UUID: Int] {
        guard let from = items.firstIndex(where: { $0.id == id }) else { return [:] }
        var reordered = items
        let moved = reordered.remove(at: from)
        let target = min(max(0, position), reordered.count)
        guard target != from else { return [:] }
        reordered.insert(moved, at: target)

        let previous = target > 0 ? reordered[target - 1].orderInDay : nil
        let next = target + 1 < reordered.count ? reordered[target + 1].orderInDay : nil
        switch (previous, next) {
        case (let low?, let high?) where high - low >= 2:
            return [id: low + (high - low) / 2]
        case (let low?, nil):
            return [id: low + spacing]
        case (nil, let high?):
            return [id: high - spacing]
        default:
            break
        }
        var changes: [UUID: Int] = [:]
        for (index, item) in reordered.enumerated() where item.orderInDay != index * spacing {
            changes[item.id] = index * spacing
        }
        // The moved occurrence's value is part of the user's decision even if it happens
        // to stay the same.
        changes[id] = target * spacing
        return changes
    }

    /// The `orderInDay` values for one plan's occurrences on one day, given in the order
    /// of their slots.
    ///
    /// - Parameters:
    ///   - existing: the stored value of each occurrence that exists and may be changed
    ///     (untouched), `nil` for one that is about to be created.
    ///   - fallback: the slot's own value (`position × spacing`) for each.
    ///
    /// The values the occurrences already have are kept as long as they are in slot
    /// order, whatever they are: renumbering a day, or moving another workout between
    /// them, does not make them out of date. When the user reorders the slots, the
    /// values they already have are handed out again in the new slot order, so the
    /// plan's workouts keep their places relative to other plans' and to workouts added
    /// by hand. New occurrences take a value between their neighbors. Only when that is
    /// impossible are all of them given their slot's value.
    static func slotOrders(existing: [Int?], fallback: [Int]) -> [Int] {
        precondition(existing.count == fallback.count)
        var values = existing
        let present = values.indices.filter { values[$0] != nil }
        let presentValues = present.compactMap { values[$0] }
        if zip(presentValues, presentValues.dropFirst()).contains(where: { $0 >= $1 }) {
            let sorted = presentValues.sorted()
            if zip(sorted, sorted.dropFirst()).contains(where: { $0 == $1 }) { return fallback }
            for (index, value) in zip(present, sorted) { values[index] = value }
        }
        for index in values.indices where values[index] == nil {
            let previous = index > 0 ? values[index - 1] : nil
            let next = values[(index + 1)...].compactMap { $0 }.first
            switch (previous, next) {
            case (let low?, let high?):
                guard high - low >= 2 else { return fallback }
                values[index] = low + (high - low) / 2
            case (let low?, nil):
                values[index] = low + spacing
            case (nil, let high?):
                values[index] = high - spacing
            case (nil, nil):
                values[index] = fallback[index]
            }
        }
        return values.map { $0 ?? 0 }
    }
}
