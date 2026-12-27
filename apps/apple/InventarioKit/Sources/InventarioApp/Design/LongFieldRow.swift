import SwiftUI

/// A text of several lines in a form. Return begins a new line, and Tab goes to `next`.
struct LongFieldRow<ID: Hashable>: View {
    private let name: LocalizedStringResource
    private let hint: LocalizedStringResource?
    /// How many lines it has at least.
    private let lines: Int
    private let id: ID
    private let next: ID?
    private let focus: FocusState<ID?>.Binding
    private let entry: Entry

    init(
        _ name: LocalizedStringResource, text: Binding<String>, hint: LocalizedStringResource? = nil, lines: Int = 4,
        focus: FocusState<ID?>.Binding, _ id: ID, next: ID? = nil
    ) {
        self.name = name
        self.hint = hint
        self.lines = lines
        self.id = id
        self.next = next
        self.focus = focus
        entry = Entry(text: text)
    }

    var body: some View {
        NamedRow(name: name, hint: hint) {
            focus.wrappedValue = id
        } field: {
            TextField(name, text: entry.shown(tab: goOn), prompt: Text(verbatim: ""), axis: .vertical)
                .fieldName(String(localized: name))
                .lineLimit(lines...)
                .focused(focus, equals: id)
                .focusMark(id)
        }
        .id(id)
    }

    private func goOn() {
        if let next { focus.wrappedValue = next }
    }
}
