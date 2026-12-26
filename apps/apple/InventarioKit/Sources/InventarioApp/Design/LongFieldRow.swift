import SwiftUI

/// A text of several lines in a form. Return begins a new line.
struct LongFieldRow<ID: Hashable>: View {
    private let name: LocalizedStringResource
    private let id: ID
    private let focus: FocusState<ID?>.Binding
    private let entry: Entry

    init(_ name: LocalizedStringResource, text: Binding<String>, focus: FocusState<ID?>.Binding, _ id: ID) {
        self.name = name
        self.id = id
        self.focus = focus
        entry = Entry(text: text)
    }

    var body: some View {
        NamedRow(name: name, hint: nil) {
            focus.wrappedValue = id
        } field: {
            TextField(name, text: entry.shown {}, prompt: Text(verbatim: ""), axis: .vertical)
                .lineLimit(4...)
                .focused(focus, equals: id)
                .focusMark(id)
        }
        .id(id)
    }
}
