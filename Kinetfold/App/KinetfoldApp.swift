import SwiftUI

/// The application entry point.
///
/// `@main` tells the compiler that this type starts the app. SwiftUI owns the
/// lifecycle: there is no `AppDelegate` and no `main.swift`. The app describes its
/// scenes declaratively, and the system creates, suspends, and restores them.
@main
struct KinetfoldApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
