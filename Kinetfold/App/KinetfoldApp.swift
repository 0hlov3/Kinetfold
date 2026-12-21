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
        #if DEBUG
            // UI tests can ask for sample workouts. `shouldSeed` refuses anything but an
            // in-memory store, so the user's data never receives them.
            if case .success(let container) = store,
                SampleWorkouts.shouldSeed(
                    location: location, arguments: ProcessInfo.processInfo.arguments)
            {
                do {
                    try SampleWorkouts.insert(into: container.mainContext)
                } catch {
                    assertionFailure("Could not insert sample workouts: \(error)")
                }
            }
            // UI tests turn animations off. On slow CI machines, XCTest otherwise waits
            // up to a minute for the app to become idle after each menu opens.
            if ProcessInfo.processInfo.arguments.contains("-KinetfoldDisableAnimations") {
                UIView.setAnimationsEnabled(false)
            }
        #endif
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
