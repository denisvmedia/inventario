import InventarioCore
import SwiftUI

struct CustomFieldsScreen: View {
    let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        OrganizeList(
            workspace: workspace, title: .Settings.webCustomFields, symbol: "list.bullet.rectangle",
            empty: .Organize.fieldsEmpty, hint: .Organize.fieldsEmptyHint, add: .Organize.addField
        ) { connection, inventory in
            try await connection.customFields(of: inventory)
        } entry: { field, _ in
            let kind = field.kind.map { String(localized: $0.title) }
            return .init(
                name: field.name, detail: [kind, itemCount(field.itemCount)].compactMap { $0 }.joined(separator: " · "),
                canEdit: kind != nil, deletion: field.deletion
            )
        } editor: { field, _ in
            FieldEditor(workspace: workspace, draft: FieldDefinition(field, currency: workspace.inventory.currency))
        }
    }
}

private extension CustomField {
    var deletion: Deletion {
        Deletion(message: .Organize.deleteFieldConfirmation(name, count: valueCount), change: .delete(self))
    }
}

private extension CustomFieldKind {
    var title: LocalizedStringResource {
        switch self {
        case .text: .Organize.fieldText
        case .longText: .Organize.fieldLongText
        case .number: .Organize.fieldNumber
        case .date: .Organize.fieldDate
        case .boolean: .Organize.fieldBoolean
        case .select: .Organize.fieldSelect
        case .url: .Organize.fieldUrl
        case .money: .Organize.fieldMoney
        case .itemLink: .Organize.fieldItemLink
        }
    }
}

private struct FieldEditor: View {
    let workspace: Workspace
    @State var draft: FieldDefinition

    private var problem: LocalizedStringResource? {
        if draft.kind == .select && draft.options.isEmpty { return .Organize.fieldOptionsHint }
        for type in draft.types.sorted() {
            if let error = draft.problem(for: type) {
                return FormProblem.value(error, limits: draft.kind.limits).text(currency: draft.currency(of: type))
            }
        }
        return nil
    }

    private var warning: LocalizedStringResource? {
        let lost = draft.losses
        guard !lost.isEmpty else { return nil }
        return .Organize.removedOptions(lost.map(\.label).joined(separator: ", "), count: lost.reduce(0) {
            $0 + $1.itemCount
        })
    }

    var body: some View {
        let field = draft.original
        EntryForm(
            workspace, title: field == nil ? .Organize.addField : .Organize.editField, label: .Organize.fieldName,
            name: field?.name, limit: 60, deletion: field?.deletion, problem: problem, warning: warning
        ) { name in
            .field(draft, name: name)
        } fields: { focus in
            if field == nil {
                Picker(.Organize.fieldType, selection: $draft.kind) {
                    ForEach(CustomFieldKind.allCases, id: \.self) { kind in Text(kind.title).tag(kind) }
                }
                .accessibilityIdentifier("field-kind")
            }
            if draft.kind == .select {
                LongFieldRow(
                    .Organize.fieldOptions, text: $draft.choices.limited(to: 10_000), hint: .Organize.fieldOptionsHint,
                    focus: focus, "options"
                )
                .accessibilityIdentifier("field-options")
            }
            Text(.Organize.fieldTypesShown).font(.headline)
            ForEach(workspace.itemTypes) { type in
                Toggle(isOn: selected(type.id)) { Text(verbatim: type.label) }
                    .accessibilityIdentifier("template-\(type.id)")
                if draft.types.contains(type.id), draft.allowsDefaults {
                    defaultRow(type, focus: focus)
                }
            }
        }
    }

    private func selected(_ id: String) -> Binding<Bool> {
        Binding { draft.types.contains(id) } set: { enabled in
            if enabled { draft.types.insert(id) } else { draft.types.remove(id) }
        }
    }

    @ViewBuilder private func defaultRow(_ type: ItemType, focus: FocusState<String?>.Binding) -> some View {
        let name = LocalizedStringResource.Organize.fieldDefault(type.label)
        let text = Binding { draft[type.id] } set: { draft[type.id] = $0.cut(to: 10_000) }
        switch draft.kind {
        case .itemLink: EmptyView()
        case .date: DefaultDate(name: name, text: text)
        case .boolean, .select:
            Picker(name, selection: selection(text)) {
                Text(.Items.noValue).tag("")
                if draft.kind == .boolean {
                    Text(.Item.yes).tag("true")
                    Text(.Item.no).tag("false")
                } else {
                    ForEach(draft.options.filter { $0.id != nil }, id: \.id) { option in
                        Text(verbatim: option.label).tag(option.id ?? "")
                    }
                }
            }
        case .longText: LongFieldRow(name, text: text, lines: 2, focus: focus, type.id)
        case .text:
            FieldRow(name, text: text, focus: focus, type.id)
                .accessibilityIdentifier("default-\(type.id)")
        case .url:
            FieldRow(name, text: text, prompt: "https://", focus: focus, type.id)
                .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
        case .money, .number:
            FieldRow(name, text: text, prompt: draft.kind == .money ? draft.currency(of: type.id) : "",
                     focus: focus, type.id)
                .keyboardType(.numbersAndPunctuation)
        }
    }

    /// Show no value if a choice went away. Retyping it before Save brings its default back, too.
    private func selection(_ text: Binding<String>) -> Binding<String> {
        Binding {
            draft.kind == .boolean || draft.options.contains { $0.id == text.wrappedValue } ? text.wrappedValue : ""
        } set: { text.wrappedValue = $0 }
    }
}

private struct DefaultDate: View {
    let name: LocalizedStringResource
    @Binding var text: String

    var body: some View {
        if text.isEmpty {
            Button { text = Day.today(in: .current).text } label: { Label(name, systemImage: "calendar.badge.plus") }
        } else {
            DatePicker(name, selection: day, displayedComponents: .date).environment(\.timeZone, .gmt)
            Button(.Shell.clear, systemImage: "xmark.circle") { text = "" }
                .accessibilityValue(Text(name))
        }
    }

    private var day: Binding<Date> {
        Binding { (Day(text) ?? .today(in: .current)).start } set: { text = Day(utc: $0).text }
    }
}
