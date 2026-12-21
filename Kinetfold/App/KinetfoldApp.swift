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

    /// The app's one current day. `@State` keeps the object for the app's lifetime; it
    /// is created here because the sample schedule (Debug) needs the same "today".
    @State private var currentDay: CurrentDay

    init() {
        let location = StoreLocation.forProcess()
        store = Result { try KinetfoldStore.makeContainer(at: location) }
        var currentDay = CurrentDay()
        #if DEBUG
            // UI tests can start the clock at a chosen instant, to test a given day or a
            // day change.
            if let clock = CurrentDay.simulatedClock(arguments: ProcessInfo.processInfo.arguments) {
                currentDay = CurrentDay(clock: clock)
            }
            // UI tests can ask for sample workouts. `shouldSeed` refuses anything but an
            // in-memory store, so the user's data never receives them.
            if case .success(let container) = store,
                SampleWorkouts.shouldSeed(
                    location: location, arguments: ProcessInfo.processInfo.arguments)
            {
                do {
                    try SampleWorkouts.insert(into: container.mainContext)
                    if SampleWorkouts.shouldSeedSchedule(
                        arguments: ProcessInfo.processInfo.arguments)
                    {
                        try SampleWorkouts.insertSchedule(
                            into: container.mainContext, today: currentDay.today,
                            now: currentDay.now)
                    }
                } catch {
                    assertionFailure("Could not insert sample data: \(error)")
                }
            }
            // UI tests turn animations off. On slow CI machines, XCTest otherwise waits
            // up to a minute for the app to become idle after each menu opens.
            if ProcessInfo.processInfo.arguments.contains("-KinetfoldDisableAnimations") {
                UIView.setAnimationsEnabled(false)
            }
        #endif
        _currentDay = State(initialValue: currentDay)
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .success(let container):
                // Puts the container and its main context into the environment, where
                // `@Query` and `@Environment(\.modelContext)` find them.
                RootView(currentDay: currentDay)
                    .modelContainer(container)
            case .failure(let error):
                StorageErrorView(error: error)
            }
        }
    }
}
