import SwiftUI

extension String {
    /// Whether there is nothing to read in it.
    var isBlank: Bool { allSatisfy(\.isWhitespace) }

    /// Whether this is `old` after a press of the Tab key on the screen of an iPad. That key writes a tab, which nobody
    /// sees, and it leaves the focus where it is. The one of a real keyboard moves the focus and writes nothing.
    func hasNewTab(after old: String) -> Bool { self != old && filter { $0 != "\t" } == old }
}

extension Binding<String> {
    /// Puts `right` in the place of what the person has just typed. The field has to show `typed` first: on iOS 26 it
    /// misses a value that changes and goes back in one update, and keeps the wrong text on the screen.
    @MainActor
    fileprivate func correct(_ typed: String, to right: String) {
        guard right != typed else { return }
        Task { if wrappedValue == typed { wrappedValue = right } }
    }
}

/// A row of a form with the name of a field above it. The name stays in sight while the field has a text. A tap
/// anywhere in the row starts typing.
private struct NamedRow<Field: View>: View {
    let name: LocalizedStringResource
    let hint: LocalizedStringResource?
    let startTyping: () -> Void
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.fieldName)
                .foregroundStyle(.brandMuted)
                // The field has the same name.
                .accessibilityHidden(true)
            field
            if let hint {
                Text(hint)
                    .font(.note)
                    .foregroundStyle(.brandMuted)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture(perform: startTyping)
        .listRowBackground(Color.brandSurface)
    }
}

/// One line of text in a form. What the owner of the text does not take, such as a letter in a number, disappears from
/// the field at once.
public struct FieldRow<ID: Hashable>: View {
    /// What the field shows.
    @State private var entry: String
    private let name: LocalizedStringResource
    private let prompt: String
    private let hint: LocalizedStringResource?
    private let id: ID
    private let next: ID?
    private let focus: FocusState<ID?>.Binding
    @Binding private var text: String

    /// The prompt is an example, which is the same in every language. `next` is the field that Return and Tab go to.
    public init(
        _ name: LocalizedStringResource, text: Binding<String>, prompt: String = "",
        hint: LocalizedStringResource? = nil, focus: FocusState<ID?>.Binding, _ id: ID, next: ID? = nil
    ) {
        self.name = name
        self.prompt = prompt
        self.hint = hint
        self.id = id
        self.next = next
        self.focus = focus
        _text = text
        _entry = State(initialValue: text.wrappedValue)
    }

    public var body: some View {
        NamedRow(name: name, hint: hint) {
            focus.wrappedValue = id
        } field: {
            TextField(name, text: $entry, prompt: Text(verbatim: prompt))
                .focused(focus, equals: id)
                .focusMark(id)
        }
        .id(id)
        .modifier(NextField(focus: focus, next: next))
        // A text field does not look at its binding again when the value there has stayed the same.
        .onChange(of: entry) { old, new in
            let isTab = new.hasNewTab(after: old)
            if !isTab { text = new }
            $entry.correct(new, to: isTab ? old : text)
            if isTab, let next { focus.wrappedValue = next }
        }
        .onChange(of: text) { entry = text }
    }
}

/// Return goes to the next field, if there is one.
private struct NextField<ID: Hashable>: ViewModifier {
    let focus: FocusState<ID?>.Binding
    let next: ID?

    func body(content: Content) -> some View {
        if let next {
            content
                .submitLabel(.next)
                .onSubmit { focus.wrappedValue = next }
        } else {
            content
        }
    }
}

/// A password in a form, with a button that shows it. It is hidden again when the app leaves the screen, because the
/// system takes a picture of it then.
public struct PasswordRow<ID: Hashable>: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShown = false
    /// Whether the field that comes has to take over the keyboard of the one that goes.
    @State private var isTakingOver = false
    private let hint: LocalizedStringResource?
    private let id: ID
    private let next: ID?
    private let focus: FocusState<ID?>.Binding
    @Binding private var password: String

    /// `next` is the field that Return and Tab go to.
    public init(
        _ password: Binding<String>, hint: LocalizedStringResource? = nil, focus: FocusState<ID?>.Binding, _ id: ID,
        next: ID? = nil
    ) {
        self.hint = hint
        self.id = id
        self.next = next
        self.focus = focus
        _password = password
    }

    public var body: some View {
        NamedRow(name: .Common.password, hint: hint) {
            focus.wrappedValue = id
        } field: {
            HStack {
                field
                    .focused(focus, equals: id)
                    .accessibilityIdentifier("password")
                    .focusMark(id)
                Button(
                    isShown ? .Common.hidePassword : .Common.showPassword, systemImage: isShown ? "eye.slash" : "eye",
                    action: toggle
                )
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("show-password")
            }
        }
        .id(id)
        .modifier(NextField(focus: focus, next: next))
        .onChange(of: password) { old, new in
            guard new.hasNewTab(after: old) else { return }
            $password.correct(new, to: old)
            if let next { focus.wrappedValue = next }
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { isShown = false }
        }
        .onChange(of: focus.wrappedValue) {
            if isTakingOver, focus.wrappedValue == nil { focus.wrappedValue = id }
            isTakingOver = false
        }
        .onChange(of: password.isEmpty) {
            if password.isEmpty { isShown = false }
        }
    }

    @ViewBuilder private var field: some View {
        if isShown {
            TextField(.Common.password, text: $password, prompt: Text(verbatim: ""))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } else {
            SecureField(.Common.password, text: $password, prompt: Text(verbatim: ""))
        }
    }

    private func toggle() {
        isTakingOver = focus.wrappedValue == id
        isShown.toggle()
    }
}
