import SwiftUI

/// A text of several lines in a form. Return begins a new line.
struct LongFieldRow<ID: Hashable>: View {
    /// What the field shows.
    @State private var entry: String
    private let name: LocalizedStringResource
    private let id: ID
    private let focus: FocusState<ID?>.Binding
    @Binding private var text: String

    init(_ name: LocalizedStringResource, text: Binding<String>, focus: FocusState<ID?>.Binding, _ id: ID) {
        self.name = name
        self.id = id
        self.focus = focus
        _text = text
        _entry = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        NamedRow(name: name, hint: nil) {
            focus.wrappedValue = id
        } field: {
            TextField(name, text: $entry, prompt: Text(verbatim: ""), axis: .vertical)
                .lineLimit(4...)
                .focused(focus, equals: id)
        }
        .id(id)
        // The owner of the text can cut it, and a text field does not look at a binding that has stayed the same.
        .onChange(of: entry) {
            text = entry
            entry = text
        }
        .onChange(of: text) { entry = text }
    }
}
