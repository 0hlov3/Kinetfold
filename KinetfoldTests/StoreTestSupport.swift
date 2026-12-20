import Foundation
import SwiftData

@testable import Kinetfold

/// A fresh in-memory store for one test. Swift Testing creates a new suite instance
/// for every test, so each test gets its own store and tests can run in parallel.
@MainActor
struct TestStore {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try KinetfoldStore.makeContainer(at: .inMemory)
    }

    func fetchAll<Model: PersistentModel>(_ type: Model.Type) throws -> [Model] {
        try context.fetch(FetchDescriptor<Model>())
    }
}

/// A directory for on-disk stores, removed afterwards.
func withTemporaryDirectory<Result>(_ body: (URL) throws -> Result) throws -> Result {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: "KinetfoldTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    return try body(directory)
}

enum TestClock {
    /// A fixed "now": 2026-12-21 08:00 in Berlin, a Monday.
    static let now = Fixture.instant(2026, 12, 21, 8)
    static let today = Fixture.date(2026, 12, 21)
}

/// A stand-in failure for tests of rollback.
struct InjectedFailure: Error, Equatable {}
