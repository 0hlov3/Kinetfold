import SwiftUI

/// Shown instead of the app when the data store cannot be opened.
///
/// The app does not crash and does not reset the store: the data stays on the device,
/// unchanged, so a later app version (or a restart, after a temporary problem such as a
/// full disk) can open it again.
struct StorageErrorView: View {
    let error: any Error

    var body: some View {
        ContentUnavailableView {
            Label(
                "Your Data Could Not Be Opened", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text(
                "Kinetfold has not changed or deleted anything. Restart the app, free up storage, or install the latest version, then try again."
            )
        } actions: {
            Text(verbatim: error.localizedDescription)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }
}

#Preview {
    StorageErrorView(error: CocoaError(.fileReadCorruptFile))
}
