import InventarioCore
import SwiftUI

/// What the person has to know before they go on: why the last try has failed, and what is saved already.
struct FormNotices: View {
    let model: FormModel

    var body: some View {
        if state != nil || model.error != nil {
            Section { row }
        }
    }

    /// One row, which the form keeps in sight as a whole when the error is new.
    @ViewBuilder private var row: some View {
        if case .changed(let both) = model.refusal {
            NoticeRow(.Form.changedElsewhere, detail: both.isEmpty ? nil : .Form.changedByBoth(names(of: both)))
                .id(errorID)
        } else if let state {
            NoticeRow(state, detail: model.error).id(errorID)
        } else if let error = model.error {
            ErrorRow(error).padding(.top, 10).padding(.bottom, 4).id(errorID)
        }
    }

    private var errorID: String { model.error.map { ErrorRow.id(String(localized: $0)) } ?? "" }

    private var state: LocalizedStringResource? {
        if model.isBusy { return nil }
        if model.form?.isPromoting == true { return .Form.promotionRetry }
        return model.form?.waitsForFiles == true ? .Form.uploadRetry : nil
    }

    private func names(of fields: [FormField]) -> String {
        fields.map { $0.name(in: model.context.fields) }.joined(separator: ", ")
    }
}

/// What the item cost, and its warranty.
struct PurchaseSection: View {
    let rows: FormRows

    var body: some View {
        @Bindable var model = rows.model
        Section {
            DisclosureGroup(isExpanded: $model.view.isPurchaseOpen) {
                SideBySide(isStacked: rows.isLarge, id: FormField.price, second: 0.4) {
                    FormLineRow(.price, .Item.purchasePrice, rows.binding(\.price), kind: .amount, in: rows)
                } second: {
                    FormLineRow(.currency, .Shell.currency, rows.binding(\.currency), kind: .currency, in: rows)
                }
                FormLineRow(
                    .value, .Item.currentValue, rows.binding(\.value), kind: .amount,
                    unit: model.context.currency, in: rows
                )
                DayRow(
                    .purchased, String(localized: .Item.purchaseDate), rows.binding(\.purchased), startsToday: true,
                    in: rows
                )
                PickRow(name: String(localized: .Items.seller), value: model.sellerName, symbol: "storefront") {
                    model.view.sheet = .seller
                }
                .accessibilityIdentifier(FormField.seller.identifier)
                if rows.values.hasWarranty {
                    DayRow(
                        .warranty, String(localized: .Form.warrantyEnd), rows.binding(\.warranty), startsToday: false,
                        in: rows
                    )
                }
                if model.hasWarrantyNotes {
                    FormTextRow(.warrantyNotes, .Form.warrantyNotes, rows.binding(\.warrantyNotes), in: rows)
                }
            } label: {
                SectionLabel(
                    title: .Form.purchaseAndWarranty, symbol: "creditcard",
                    isMarked: !model.view.isPurchaseOpen && model.isSuggested(in: FormField.purchase)
                )
                .accessibilityIdentifier("purchase")
            }
            .listRowBackground(Color.brandSurface)
        }
    }
}

/// What few items have.
struct MoreSection: View {
    let rows: FormRows

    var body: some View {
        @Bindable var model = rows.model
        Section {
            DisclosureGroup(isExpanded: $model.view.isMoreOpen) {
                // Without a short name, the server gets the start of the name.
                FormLineRow(
                    .shortName, .Form.shortName, rows.binding(\.shortName), prompt: String(rows.values.name.prefix(40)),
                    in: rows
                )
                FormTextRow(
                    .moreSerials, .Form.moreSerials, rows.binding(\.moreSerials), kind: .code, hint: .Form.onePerLine,
                    in: rows
                )
                FormTextRow(
                    .partNumbers, .Item.partNumbers, rows.binding(\.partNumbers), kind: .code, hint: .Form.onePerLine,
                    in: rows
                )
                FormTextRow(
                    .webLinks, .Form.webAddresses, rows.binding(\.webLinks), kind: .link, hint: .Form.onePerLine,
                    in: rows
                )
            } label: {
                SectionLabel(
                    title: .Form.moreFields, symbol: "list.bullet.rectangle",
                    isMarked: !model.view.isMoreOpen && model.isSuggested(in: FormField.more)
                )
                .accessibilityIdentifier("more")
            }
            .listRowBackground(Color.brandSurface)
        }
    }
}

private struct SectionLabel: View {
    let title: LocalizedStringResource
    let symbol: String
    /// Whether a suggestion is in the section while it is closed.
    let isMarked: Bool

    var body: some View {
        HStack {
            Label(title, systemImage: symbol).foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            if isMarked { SuggestionMark() }
        }
        .padding(.vertical, 8)
    }
}

/// The fields that the inventory defines itself, each with the control for its kind.
struct CustomFieldsSection: View {
    let rows: FormRows

    var body: some View {
        Section {
            // Without the list, the form cannot show the values that it has.
            if rows.model.lacksCustomFields, let failure = rows.model.workspace.customFieldsFailure {
                FailureRow(failure) { Task { await rows.model.workspace.loadLists() } }
                    .listRowBackground(Color.brandSurface)
            }
            ForEach(rows.customFields) { field in
                CustomFieldRow(field: field, rows: rows)
            }
        } header: {
            SectionName(.Form.webCustomFields)
        }
    }
}

private struct CustomFieldRow: View {
    let field: CustomField
    let rows: FormRows

    private var id: FormField { .custom(field.id) }
    private var name: String { id.name(in: rows.customFields) }
    private var title: LocalizedStringResource { LocalizedStringResource(stringLiteral: name) }
    private var text: String { rows.values.typed(field.id) }

    /// A blank text clears the value on the server.
    private var value: Binding<String> {
        Binding { text } set: { new in
            rows.model.change { $0.custom[field.id] = .value(new.isBlank ? .null : .text(new)) }
        }
    }

    /// A number stays as it is typed.
    private var number: Binding<String> {
        Binding { text } set: { new in
            rows.model.change { $0.type(new, into: field, usual: rows.model.context.currency) }
        }
    }

    var body: some View {
        switch field.kind {
        case .longText: FormTextRow(id, title, value, in: rows)
        case .number: FormLineRow(id, title, number, kind: .number, in: rows)
        case .money: money
        case .date: DayRow(id, name, value, startsToday: true, in: rows)
        case .boolean, .select: ChoiceFieldRow(field: field, name: name, rows: rows)
        case .itemLink:
            LinkedItemRow(name: name, id: text, model: rows.model) { rows.model.view.sheet = .link(field.id) }
                .accessibilityIdentifier(id.identifier)
        case .url: FormLineRow(id, title, value, kind: .link, prompt: "https://", in: rows)
        case .text, nil: FormLineRow(id, title, value, in: rows)
        }
    }

    private var money: some View {
        SideBySide(isStacked: rows.isLarge, id: id, second: 0.4) {
            FormLineRow(id, title, number, kind: .number, in: rows)
        } second: {
            FormLineRow(
                .customCurrency(field.id), .Shell.currency,
                Binding { rows.values.currency(ofCustom: field.id) ?? rows.model.context.currency } set: { new in
                    rows.model.change { $0.setCurrency(new, ofCustom: field.id) }
                }, kind: .currency, in: rows
            )
            .disabled(text.isBlank)
        }
    }
}

/// A list of choices is short, so a menu is quicker than a sheet.
private struct ChoiceFieldRow: View {
    let field: CustomField
    let name: String
    let rows: FormRows

    private var text: String { rows.values.typed(field.id) }

    var body: some View {
        let options = field.kind == .boolean
            ? [("true", String(localized: .Item.yes)), ("false", String(localized: .Item.no))]
            : field.options.map { ($0.id, $0.label) }
        return CheckedRow(field: .custom(field.id), rows: rows) { menu(options) }
    }

    private func menu(_ options: [(String, String)]) -> some View {
        Menu {
            Picker(selection: Binding { text } set: { choose($0) }) {
                Text(.Items.noValue).tag("")
                ForEach(options, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
            } label: {
                Text(verbatim: name)
            }
            .pickerStyle(.inline)
        } label: {
            // A draft can have something else.
            let shown = text.isBlank ? String(localized: .Items.noValue) : options.first { $0.0 == text }?.1 ?? text
            PickLabel(name: name, value: shown)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(FormField.custom(field.id).identifier)
    }

    private func choose(_ option: String) {
        let value: JSONValue = option.isEmpty ? .null : field.kind == .boolean ? .flag(option == "true") : .text(option)
        rows.model.change { $0.custom[field.id] = .value(value) }
    }
}

/// The item that a custom field leads to. The value is its id, so the name comes from the server.
private struct LinkedItemRow: View {
    @State private var found: (id: String, name: String)?
    let name: String
    let id: String
    let model: FormModel
    let action: () -> Void

    var body: some View {
        PickRow(name: name, value: value, symbol: "link", action: action)
            .task(id: id) {
                guard !id.isBlank, found?.id != id, let name = await model.name(ofItem: id) else { return }
                found = (id, name)
            }
    }

    private var value: String {
        if id.isBlank { return String(localized: .Items.noValue) }
        return found?.id == id ? found?.name ?? "" : String(localized: .Item.linkedItem)
    }
}
