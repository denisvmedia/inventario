import InventarioCore
import SwiftUI

/// The sellers, and a page for a new one.
struct SellerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Bindable var model: FormModel

    var body: some View {
        let sellers = model.sellers
        NavigationStack {
            ChoicePage(title: .Items.seller, count: sellers.count) { text in
                if text.isEmpty { row(Text(.Form.noSeller), "", symbol: "square.dashed") }
                ForEach(sellers.filter { $0.name.isFound(by: text) }) {
                    row(Text(verbatim: $0.name), $0.id, symbol: "storefront")
                }
                Button {
                    model.view.seller = [:]
                } label: {
                    Label(.Form.addSeller, systemImage: "plus")
                }
                .listRowBackground(Color.brandSurface)
                .accessibilityIdentifier("add-seller")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close-choice")
                }
            }
        }
        .presentationDetents(typeSize.isAccessibilitySize || sellers.count > 12 ? [.large] : [.medium, .large])
        .sheet(isPresented: Binding { model.view.seller != nil } set: { if !$0 { model.view.seller = nil } }) {
            NewSellerSheet(model: model) { dismiss() }
        }
    }

    private func row(_ text: Text, _ id: Seller.ID, symbol: String) -> some View {
        ChoiceRow(text: text, symbol: symbol, isChosen: model.form?.values.seller == id) {
            model.change { $0.seller = id }
            dismiss()
        }
        .accessibilityIdentifier(id.isEmpty ? "no-seller" : "seller-\(id)")
    }
}

private struct NewSellerSheet: View {
    private enum Field: String {
        case name, website, contact, note
    }

    /// The most code points that the server takes.
    private static let limits: [Field: Int] = [.name: 100, .website: 2048, .contact: 500, .note: 2000]
    private static let lines = [
        FormLine("name", isRequired: true), FormLine("website", .url), FormLine("contact"), FormLine("note")
    ]

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var submission = Submission()
    @State private var isAsked = false
    let model: FormModel
    /// Closes the choice below, because the new seller is chosen then.
    let done: () -> Void

    var body: some View {
        SheetPage(
            title: .Form.addSeller, isBusy: submission.isBusy, isEdited: values.values.contains { !$0.isBlank },
            error: error, focus: focus
        ) {
            Section {
                FieldRow(.Form.sellerName, text: text(.name), focus: $focus, .name, next: .website)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("seller-name")
                if let nameError { ErrorRow(nameError) }
                FieldRow(
                    .Form.website, text: text(.website), prompt: "https://", focus: $focus, .website, next: .contact
                )
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("seller-website")
                if let websiteError { ErrorRow(websiteError) }
                FieldRow(.Form.contact, text: text(.contact), focus: $focus, .contact, next: .note)
                    .accessibilityIdentifier("seller-contact")
                LongFieldRow(.Item.notes, text: text(.note), lines: 2, focus: $focus, .note)
                    .accessibilityIdentifier("seller-note")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: submit)
        }
        .onAppear { if values.isEmpty { focus = .name } }
    }

    private var values: [String: String] { model.view.seller ?? [:] }

    private func text(_ field: Field) -> Binding<String> {
        Binding { values[field.rawValue] ?? "" } set: { new in
            // The page can be gone while its last key arrives.
            guard model.view.seller != nil else { return }
            model.view.seller?[field.rawValue] = new.cut(to: Self.limits[field] ?? 0)
            submission.reset()
        }
    }

    private var nameError: LocalizedStringResource? {
        isAsked && text(.name).wrappedValue.isBlank ? .Form.nameNeeded : nil
    }

    private var websiteError: LocalizedStringResource? {
        let (line, address) = (Self.lines[1], text(.website).wrappedValue)
        guard line.problem(in: address) != nil else { return nil }
        return isAsked || focus != .website || !line.canBecomeValid(address) ? .Item.webAddressError : nil
    }

    private var error: LocalizedStringResource? { submission.failure?.text ?? nameError ?? websiteError }

    private func submit() {
        guard FormLine.isReady(Self.lines, with: values) else {
            isAsked = true
            focus = text(.name).wrappedValue.isBlank ? .name : .website
            return
        }
        submission.run { [model, values] in
            try await model.addSeller(values)
        } onSuccess: {
            model.view.seller = nil
            done()
        }
    }
}
