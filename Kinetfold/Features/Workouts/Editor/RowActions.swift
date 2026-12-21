import SwiftUI

/// Moving and deleting rows of an editor list without gestures.
///
/// Dragging to reorder and swiping to delete are gestures that VoiceOver users and many
/// others cannot perform. Each row also offers the same operations as VoiceOver actions
/// (swipe up or down with one finger to choose) and in its context menu.
struct RowAction: Identifiable {
    let title: LocalizedStringResource
    let systemImage: String
    var role: ButtonRole?
    let perform: () -> Void

    var id: String { String(localized: title) }

    static func moveUp(_ perform: @escaping () -> Void) -> RowAction {
        RowAction(title: "Move Up", systemImage: "arrow.up", perform: perform)
    }

    static func moveDown(_ perform: @escaping () -> Void) -> RowAction {
        RowAction(title: "Move Down", systemImage: "arrow.down", perform: perform)
    }

    static func delete(_ perform: @escaping () -> Void) -> RowAction {
        RowAction(title: "Delete", systemImage: "trash", role: .destructive, perform: perform)
    }
}

extension View {
    /// Offers `actions` as VoiceOver actions and in a context menu.
    func rowActions(_ actions: [RowAction]) -> some View {
        self
            .accessibilityActions {
                ForEach(actions) { action in
                    Button(action: action.perform) { Text(action.title) }
                }
            }
            .contextMenu {
                ForEach(actions) { action in
                    Button(role: action.role, action: action.perform) {
                        Label {
                            Text(action.title)
                        } icon: {
                            Image(systemName: action.systemImage)
                        }
                    }
                }
            }
    }

    /// Marks a row whose element has a validation problem, with an icon and for
    /// VoiceOver.
    func problemBadge(_ hasProblem: Bool) -> some View {
        HStack {
            self
            if hasProblem {
                Spacer(minLength: 8)
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel(Text("Needs attention"))
            }
        }
    }
}
