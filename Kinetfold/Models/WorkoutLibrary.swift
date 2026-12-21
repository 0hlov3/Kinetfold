import Foundation

/// What the library shows: a search and an activity filter.
///
/// The library is filtered and sorted in memory rather than in the store query. A
/// personal library holds tens to hundreds of templates, and doing it here keeps the
/// rules (locale-aware matching and ordering) in one pure, tested place.
nonisolated struct LibraryFilter: Hashable, Sendable {
    var searchText = ""
    /// `nil` shows every activity.
    var activity: ActivityKind?

    var isActive: Bool {
        activity != nil || !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Whether a workout with `name` and `activityRaw` passes the filter. The search
    /// ignores case, diacritics, and character width, like the system's search fields.
    func matches(name: String, activityRaw: String, locale: Locale) -> Bool {
        if let activity, activity.rawValue != activityRaw { return false }
        let search = searchText.trimmingCharacters(in: .whitespaces)
        guard !search.isEmpty else { return true }
        return name.range(
            of: search, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: locale) != nil
    }
}

/// The order of the library: by name, as the user's language sorts it, with numbers
/// compared by value ("Run 2" before "Run 10"). Workouts may share a name, so ties are
/// broken by creation time and then by ID, which keeps the order stable.
nonisolated struct LibrarySortKey: Hashable, Sendable {
    var name: String
    var createdAt: Date
    var id: UUID

    static func areInIncreasingOrder(
        _ lhs: LibrarySortKey, _ rhs: LibrarySortKey, locale: Locale
    ) -> Bool {
        let byName = lhs.name.compare(
            rhs.name, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil,
            locale: locale)
        if byName != .orderedSame { return byName == .orderedAscending }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
