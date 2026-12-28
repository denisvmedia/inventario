import InventarioCore
import SwiftUI

/// The fields of a form.
struct FormContent: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var height
    @Namespace private var page
    @FocusState private var focus: FormField?
    /// The day whose calendar is open.
    @State private var openDay: FormField?
    /// Whether the person has not been in another field than the name. It is below the files at the top, and the form
    /// would hide them when it scrolls to the name while its sheet still moves.
    @State private var isAtStart = true
    @Bindable var model: FormModel

    var body: some View {
        let rows = FormRows(
            model: model, focus: $focus, openDay: $openDay, isLarge: typeSize.isAccessibilitySize
        )
        // Between two fields, no field has the focus for a moment.
        let target = model.wish ?? focus
        ActionForm(
            error: model.error, focus: isAtStart && target == .name && model.asked == nil ? nil : target.map(rows.row)
        ) {
            FormFilesSection(model: model, attaching: model.attaching)
            RecognitionRow(model: model)
            FormNotices(model: model)
            Group {
                BasicsSection(rows: rows)
                MakerSection(rows: rows)
                if !rows.customFields.isEmpty || model.lacksCustomFields { CustomFieldsSection(rows: rows) }
                PurchaseSection(rows: rows)
                MoreSection(rows: rows)
            }
            .disabled(!model.isEditable)
            if model.form?.isUnsaved == true {
                Section {
                    Button(action: model.saveDraft) {
                        Text(.Form.saveDraft).fontWeight(.medium).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .disabled(model.isBusy)
                    .listRowBackground(Color.brandSurface)
                    .accessibilityIdentifier("save-draft")
                }
            }
        } action: {
            if target != nil, height != .compact {
                keyboardBar.buttonStyle(.glass)
            } else {
                // Save is in the bar at the top. An empty view here would take the whole height.
                Color.clear.frame(height: 0)
            }
        }
        .insists(on: $model.wish, in: page)
        .onChange(of: model.wish) { if let wish = model.wish { focus = wish } }
        .onChange(of: focus) { old, new in
            if let new, new != .name { isAtStart = false }
            model.focus = new
            if let old, old != new { model.leave(old) }
        }
        .toolbar {
            // A phone on its side has no room above its keyboard.
            if target != nil, height == .compact { ToolbarItem(placement: .topBarTrailing) { keyboardBar } }
        }
        .modifier(FormSheets(model: model, attaching: model.attaching))
        .picksFiles(model.attaching, captures: model.captures) {
            model.fileFailure = $0
        } take: {
            model.add($0)
            // The keyboard would keep the suggestion for the name out of its field.
            if model.expectsRecognition { focus = nil }
            model.askForTheName()
        }
        .onAppear {
            // At accessibility sizes, automatic focus scrolls the first action under the sheet header.
            if !model.isRestored, !typeSize.isAccessibilitySize { model.askForTheName() }
        }
    }

    /// The way from one field to the next for the keyboards without Return, and for the texts in which it begins a new
    /// line. It is a part of the form: the bar that the system puts above a keyboard floats over the list, which makes
    /// no room for it, and covers the field.
    private var keyboardBar: some View {
        let order = model.fieldOrder
        let place = focus.flatMap(order.firstIndex)
        return HStack(spacing: 10) {
            Button(.Form.fieldPrevious, systemImage: "chevron.up") { place.map { model.wish = order[$0 - 1] } }
                .disabled(place == nil || place == 0)
                .accessibilityIdentifier("previous-field")
            Button(.Form.fieldNext, systemImage: "chevron.down") { focus.map(model.goOn) }
                .disabled(place == nil || place == order.count - 1)
                .accessibilityIdentifier("next-field")
            Spacer(minLength: 0)
            Button(.Form.hideKeyboard, systemImage: "keyboard.chevron.compact.down") {
                model.wish = nil
                focus = nil
            }
            .accessibilityIdentifier("hide-keyboard")
        }
        .labelStyle(.iconOnly)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// What it is, how many there are, and where.
private struct BasicsSection: View {
    let rows: FormRows

    var body: some View {
        let model = rows.model
        Section {
            FormLineRow(.name, .Form.itemName, rows.binding(\.name), in: rows)
            SideBySide(isStacked: rows.isLarge, id: FormField.quantity, second: 0.4) {
                CheckedRow(field: .type, rows: rows) {
                    PickRow(
                        name: String(localized: .Items.filterType), value: model.typeName,
                        symbol: ItemType.symbol(of: model.form?.values.type ?? "", in: model.context.types)
                    ) {
                        model.view.sheet = .type
                    }
                    .disabled(model.context.types.isEmpty)
                    .accessibilityIdentifier(FormField.type.identifier)
                }
            } second: {
                FormLineRow(.quantity, .Item.quantityLabel, rows.binding(\.quantity), kind: .count, in: rows)
            }
            if let failure = model.typeFailure {
                FailureRow(failure) { Task { await model.loadTypes() } }.listRowBackground(Color.brandSurface)
            }
            PickRow(name: String(localized: .Items.area), value: model.areaName, symbol: "mappin.and.ellipse") {
                model.view.sheet = .area
            }
            .accessibilityIdentifier(FormField.area.identifier)
        }
    }
}

private struct MakerSection: View {
    let rows: FormRows

    var body: some View {
        Section {
            SideBySide(isStacked: rows.isLarge, id: FormField.brand) {
                FormLineRow(.brand, .Form.brand, rows.binding(\.brand), kind: .name, in: rows)
            } second: {
                FormLineRow(.model, .Form.model, rows.binding(\.model), in: rows)
            }
            FormLineRow(.serial, .Item.serialNumber, rows.binding(\.serial), kind: .code, in: rows)
            FormTextRow(.notes, .Item.notes, rows.binding(\.notes), in: rows)
            PickRow(name: String(localized: .Items.webTags), value: rows.model.tagNames, symbol: "tag") {
                rows.model.view.sheet = .tags
            }
            .accessibilityIdentifier(FormField.tags.identifier)
            .environment(\.isSuggested, rows.model.isSuggested(.tags))
        }
    }
}

extension FormModel {
    /// The fields with a text that are in the form now, in their order. Return goes from one to the next.
    var fieldOrder: [FormField] {
        guard let form else { return [] }
        let own = form.fields(in: context).flatMap { field -> [FormField] in
            switch field.kind {
            case .text, .longText, .number, .url: [.custom(field.id)]
            case .money: [.custom(field.id), .customCurrency(field.id)]
            case .date, .boolean, .select, .itemLink, nil: []
            }
        }
        let purchase: [FormField] = [.price, .currency, .value] + (hasWarrantyNotes ? [.warrantyNotes] : [])
        return [.name, .quantity, .brand, .model, .serial, .notes] + own
            + (view.isPurchaseOpen ? purchase : [])
            + (view.isMoreOpen ? [.shortName, .moreSerials, .partNumbers, .webLinks] : [])
    }

    func goOn(after field: FormField) {
        if let next = fieldOrder.element(after: field) { wish = next }
    }

    var hasWarrantyNotes: Bool {
        guard let values = form?.values else { return false }
        return values.hasWarranty && !(values.warranty.isBlank && values.warrantyNotes.isBlank)
    }

    /// Whether the item has values of fields that the app does not know, because their list is missing.
    var lacksCustomFields: Bool {
        workspace.customFieldsFailure != nil && form?.hasUnknownField(in: context) == true
    }

    var typeName: String {
        let slug = form?.values.type ?? ""
        return context.types.first { $0.slug == slug }?.label ?? slug
    }

    var areaName: String {
        guard let area = form?.values.area, !area.isBlank else { return String(localized: .Items.unassigned) }
        return workspace.name(ofArea: area) ?? "…"
    }

    var tagNames: String {
        guard let tags = form?.values.tags, !tags.isEmpty else { return String(localized: .Items.noValue) }
        return tags.map(workspace.label(ofTag:)).joined(separator: ", ")
    }

    var sellerName: String {
        guard let id = form?.values.seller, !id.isBlank else { return String(localized: .Form.noSeller) }
        return sellers.first { $0.id == id }?.name ?? "…"
    }
}

extension [FormField] {
    func element(after field: FormField) -> FormField? {
        firstIndex(of: field).flatMap { dropFirst($0 + 1).first }
    }
}

extension ItemType {
    static func symbol(of slug: String, in types: [ItemType]) -> String {
        types.first { $0.slug == slug }?.symbol ?? symbol(of: slug)
    }
}
