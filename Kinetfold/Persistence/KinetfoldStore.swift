import Foundation
import SwiftData

/// Where the persistent store lives.
nonisolated enum StoreLocation: Hashable, Sendable {
    /// The app's normal store in Application Support.
    case applicationDefault
    /// A store file at a specific URL, for tests of persistence across restarts.
    case file(URL)
    /// A store that disappears with the container: tests, previews, and UI tests.
    case inMemory

    /// The launch argument that makes the app use an in-memory store (UI tests).
    static let inMemoryArgument = "-KinetfoldInMemoryStore"

    /// The location for this process.
    ///
    /// Unit tests run inside the app (the app is the test host), so the app's own
    /// startup must not open the user's store either. XCTest sets
    /// `XCTestConfigurationFilePath` in the host's environment, for Swift Testing too.
    static func forProcess(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> StoreLocation {
        // Tests and UI tests only run Debug builds. A Release build (TestFlight, App
        // Store) always opens the user's store, whatever its launch arguments say.
        #if DEBUG
            let isTestHost =
                environment["XCTestConfigurationFilePath"] != nil
                || environment["XCTestBundlePath"] != nil
                || environment["XCTestSessionIdentifier"] != nil
            if isTestHost || arguments.contains(inMemoryArgument) { return .inMemory }
        #endif
        return .applicationDefault
    }
}

/// Creates the app's `ModelContainer`.
///
/// A `ModelContainer` owns the schema and the store file; a `ModelContext` is the
/// change-tracking workspace you read and write through, roughly a long-lived unit of
/// work. Views get the main context from the environment (`@Environment(\.modelContext)`).
nonisolated enum KinetfoldStore {
    /// Opens (or creates) the store at `location`.
    ///
    /// Throws if the store cannot be opened, for example because the file is damaged or
    /// was written by a newer schema. It never deletes or replaces an existing store:
    /// the caller shows the error and the file stays as it is.
    ///
    /// CloudKit is disabled explicitly. SwiftData would otherwise start syncing on its
    /// own as soon as the app gained an iCloud entitlement.
    static func makeContainer(at location: StoreLocation) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let configuration: ModelConfiguration
        switch location {
        case .applicationDefault:
            configuration = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        case .file(let url):
            configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        case .inMemory:
            // A unique name keeps in-memory stores of parallel tests apart.
            configuration = ModelConfiguration(
                UUID().uuidString, schema: schema, isStoredInMemoryOnly: true,
                cloudKitDatabase: .none)
        }
        return try ModelContainer(
            for: schema, migrationPlan: KinetfoldMigrationPlan.self,
            configurations: [configuration])
    }
}

nonisolated extension ModelContext {
    /// Applies a group of changes atomically and saves them.
    ///
    /// 1. Changes that are already pending in the context (for example a field a view
    ///    edited directly, which autosave has not written yet) are saved first. If that
    ///    save fails, the error is thrown, `changes` does not run, and the pending
    ///    changes are left as they are.
    /// 2. `changes` runs, then the context is saved.
    /// 3. If `changes` throws, or that save fails, `rollback()` discards the unsaved
    ///    changes, which at this point are only the ones `changes` made, and the objects
    ///    return to their saved state. Without this, half-applied changes would stay
    ///    visible to views and autosave would write them later.
    ///
    /// The store writes a save in one SQLite transaction, so a successful save persists
    /// all of the changes and a failed one none of them.
    ///
    /// Call it on the context's own actor, and do not nest calls: an inner `commit` would
    /// save part of the outer operation.
    @discardableResult
    func commit<Result>(_ changes: () throws -> Result) throws -> Result {
        if hasChanges { try save() }
        do {
            let result = try changes()
            try save()
            return result
        } catch {
            rollback()
            throw error
        }
    }
}
