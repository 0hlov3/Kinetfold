import SwiftUI

/// Identifies a text field in an editor, so the keyboard's Done button can end editing
/// and the editor can focus a field. `tag` tells fields of the same kind apart.
enum EditorFocus: Hashable {
    case title
    case customActivityName
    case notes
    case exerciseName
    case number(String)
    case minutes(String)
    case seconds(String)
}

/// A problem below an input field, in red with an icon so it does not rely on color.
struct InputProblemText: View {
    let problem: InputProblem
    @Environment(\.locale) private var locale

    var body: some View {
        Label(problem.message(locale: locale), systemImage: "exclamationmark.circle")
            .font(.footnote)
            .foregroundStyle(.red)
    }
}

/// A row with a title and a numeric text field followed by its unit, such as
/// "Weight [62,5] kg".
///
/// The field holds text, not a number: what the user sees is what is parsed when the
/// editor saves, so a typo is reported instead of silently keeping the previous value.
struct NumberField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let unit: LocalizedStringKey
    var keyboard: UIKeyboardType = .decimalPad
    var problem: InputProblem?
    var focus: FocusState<EditorFocus?>.Binding
    let tag: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                HStack(spacing: 4) {
                    TextField(title, text: $text, prompt: Text(verbatim: "0"))
                        .keyboardType(keyboard)
                        .multilineTextAlignment(.trailing)
                        .focused(focus, equals: .number(tag))
                        .accessibilityIdentifier("field-\(tag)")
                        .accessibilityLabel(title)
                        .accessibilityValue(text.isEmpty ? Text("Empty") : Text(verbatim: text))
                        .accessibilityHint(Text(unit))
                    Text(unit)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            } label: {
                Text(title)
            }
            if let problem { InputProblemText(problem: problem) }
        }
    }
}

/// A duration as two number fields, minutes and seconds: "[4] min [30] s".
///
/// Two plain fields work with the number keyboard, Dynamic Type, and VoiceOver, unlike a
/// wheel picker. At accessibility text sizes the fields go below the title.
struct DurationField: View {
    let title: LocalizedStringKey
    @Binding var value: DurationInput
    var unitSuffix: LocalizedStringKey?
    var problem: InputProblem?
    var focus: FocusState<EditorFocus?>.Binding
    let tag: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if dynamicTypeSize.isAccessibilitySize {
                Text(title)
                fields
            } else {
                LabeledContent {
                    fields
                } label: {
                    Text(title)
                }
            }
            if let problem { InputProblemText(problem: problem) }
        }
    }

    private var fields: some View {
        HStack(spacing: 4) {
            TextField("Minutes", text: $value.minutes, prompt: Text(verbatim: "0"))
                .focused(focus, equals: .minutes(tag))
                .accessibilityIdentifier("minutes-\(tag)")
                .accessibilityLabel(Text("\(Text(title)), minutes"))
                .accessibilityValue(
                    value.minutes.isEmpty ? Text("Empty") : Text(verbatim: value.minutes)
                )
                .frame(minWidth: 36)
            Text("min").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Seconds", text: $value.seconds, prompt: Text(verbatim: "00"))
                .focused(focus, equals: .seconds(tag))
                .accessibilityIdentifier("seconds-\(tag)")
                .accessibilityLabel(Text("\(Text(title)), seconds"))
                .accessibilityValue(
                    value.seconds.isEmpty ? Text("Empty") : Text(verbatim: value.seconds)
                )
                .frame(minWidth: 28)
            Text("s").foregroundStyle(.secondary).accessibilityHidden(true)
            if let unitSuffix {
                Text(unitSuffix).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .keyboardType(.numberPad)
        .multilineTextAlignment(.trailing)
        .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: false)
    }
}

extension View {
    /// Adds a Done button above the keyboard that ends editing; the number keyboards
    /// have no return key of their own.
    func keyboardDoneButton(_ focus: FocusState<EditorFocus?>.Binding) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus.wrappedValue = nil }
                    .accessibilityIdentifier("keyboard-done")
            }
        }
    }
}
