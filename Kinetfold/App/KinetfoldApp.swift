import SwiftData
import SwiftUI

/// The application entry point.
///
/// `@main` tells the compiler that this type starts the app. SwiftUI owns the
/// lifecycle: there is no `AppDelegate` and no `main.swift`. The app describes its
/// scenes declaratively, and the system creates, suspends, and restores them.
@main
struct KinetfoldApp: App {
    /// The opened store, or why it could not be opened. SwiftUI creates the `App` value
    /// once per launch, so the store is opened once.
    private let store: Result<ModelContainer, any Error>

    init() {
        let location = StoreLocation.forProcess()
        store = Result { try KinetfoldStore.makeContainer(at: location) }
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                // Puts the container and its main context into the environment, where
                // `@Query` and `@Environment(\.modelContext)` find them.
                RootView()
                    .modelContainer(container)
            case .failure(let error):
                StorageErrorView(error: error)
            }
        }
    }
}
