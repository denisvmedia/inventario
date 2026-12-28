import SwiftUI

extension String {
    /// Whether there is nothing to read in it.
    var isBlank: Bool { allSatisfy(\.isWhitespace) }

    fileprivate var withoutTabs: String { filter { $0 != "\t" } }

    /// Whether this is `old` after a press of the Tab key on the screen of an iPad. That key writes a tab, which nobody
    /// sees, and it leaves the focus where it is. The one of a real keyboard moves the focus and writes nothing.
    func hasNewTab(after old: String) -> Bool { count > old.count && withoutTabs == old.withoutTabs }
}

/// What a field shows, and what becomes of the keys. A key gets to the owner of the text at once. `onChange` and
/// `task(id:)` cannot do that: SwiftUI leaves out the last call when several keys come almost at the same moment.
@MainActor
struct Entry: DynamicProperty {
    @Binding var text: String
    /// What is in the field while the owner has made another `text` of it.
    @State private var wrong: (shown: String, text: String)?
    /// Counts the changes that the person has made.
    @State private var turn = 0

    private var shown: String {
        if let wrong, wrong.text == text { wrong.shown } else { text }
    }

    /// `tab` is called for the Tab key. No text has a tab in it, because nobody would see it.
    func shown(tab: @escaping () -> Void) -> Binding<String> {
        Binding {
            shown
        } set: { new in
            let isTab = new.hasNewTab(after: shown)
            text = new.withoutTabs
            wrong = text == new ? nil : (new, text)
            turn += 1
            if isTab { tab() }
            if wrong != nil { settle(turn) }
        }
    }

    /// Puts the text of the owner in the field, unless another key has come. The field has to show the wrong text
    /// first: iOS 26 misses a value that changes and goes back in one update, and keeps the wrong one on the screen.
    private func settle(_ last: Int) {
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            if turn == last { wrong = nil }
        }
    }
}

/// A row of a form with the name of a field above it. The name stays in sight while the field has a text. A tap
/// anywhere in the row starts typing.
struct NamedRow<Field: View>: View {
    let name: LocalizedStringResource
    let hint: LocalizedStringResource?
    let startTyping: () -> Void
    @ViewBuilder let field: Field
    @Environment(\.isSuggested) private var isSuggested

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(name)
                    .font(.fieldName)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.brandMuted)
                    // The field has the same name.
                    .accessibilityHidden(true)
                if isSuggested { SuggestionMark().accessibilityHidden(true) }
            }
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
    private let name: LocalizedStringResource
    private let prompt: String
    private let hint: LocalizedStringResource?
    private let id: ID
    private let next: ID?
    private let focus: FocusState<ID?>.Binding
    private let entry: Entry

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
        entry = Entry(text: text)
    }

    public var body: some View {
        NamedRow(name: name, hint: hint) {
            focus.wrappedValue = id
        } field: {
            TextField(name, text: entry.shown(tab: goOn), prompt: Text(verbatim: prompt))
                .fieldName(String(localized: name))
                .focused(focus, equals: id)
                .focusMark(id)
        }
        .id(id)
        .modifier(NextField(focus: focus, next: next))
    }

    private func goOn() {
        if let next { focus.wrappedValue = next }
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
    private let name: LocalizedStringResource
    private let identifier: String
    private let hint: LocalizedStringResource?
    private let id: ID
    private let next: ID?
    private let focus: FocusState<ID?>.Binding
    private let entry: Entry

    /// A form with two passwords gives each a `name` and an `identifier` of its own. `next` is the field that Return
    /// and Tab go to.
    public init(
        _ password: Binding<String>, name: LocalizedStringResource? = nil, identifier: String = "password",
        hint: LocalizedStringResource? = nil, focus: FocusState<ID?>.Binding, _ id: ID, next: ID? = nil
    ) {
        self.name = name ?? .Common.password
        self.identifier = identifier
        self.hint = hint
        self.id = id
        self.next = next
        self.focus = focus
        entry = Entry(text: password)
    }

    public var body: some View {
        NamedRow(name: name, hint: hint) {
            focus.wrappedValue = id
        } field: {
            HStack {
                field
                    .accessibilityLabel(Text(name))
                    .focused(focus, equals: id)
                    .accessibilityIdentifier(identifier)
                    .focusMark(id)
                Button(action: toggle) {
                    Label(
                        isShown ? .Common.hidePassword : .Common.showPassword,
                        systemImage: isShown ? "eye.slash" : "eye"
                    )
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("show-password")
            }
        }
        .id(id)
        .modifier(NextField(focus: focus, next: next))
        .onChange(of: scenePhase) {
            if scenePhase != .active { isShown = false }
        }
        .onChange(of: focus.wrappedValue) {
            if isTakingOver, focus.wrappedValue == nil { focus.wrappedValue = id }
            isTakingOver = false
        }
        .onChange(of: entry.text.isEmpty) {
            if entry.text.isEmpty { isShown = false }
        }
    }

    @ViewBuilder private var field: some View {
        if isShown {
            TextField(name, text: entry.shown(tab: goOn), prompt: Text(verbatim: ""))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } else {
            SecureField(name, text: entry.shown(tab: goOn), prompt: Text(verbatim: ""))
        }
    }

    private func goOn() {
        if let next { focus.wrappedValue = next }
    }

    private func toggle() {
        isTakingOver = focus.wrappedValue == id
        isShown.toggle()
    }
}
