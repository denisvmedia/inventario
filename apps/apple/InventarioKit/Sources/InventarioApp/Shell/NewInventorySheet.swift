import InventarioCore
import SwiftUI

/// What is in the form for a new inventory.
struct NewInventoryForm: Equatable {
    var name = "" {
        didSet { name = name.cut(to: NewInventory.longestName) }
    }
    var currency: String {
        didSet { currency = currency.uppercased().cut(to: 3) }
    }
    var description = "" {
        didSet { description = description.cut(to: NewInventory.longestDescription) }
    }
    /// Blank for none.
    var icon = ""
    var hasCollectionSet = false

    /// Nil while the form cannot be sent.
    var inventory: NewInventory? {
        NewInventory(
            name: name, currency: currency, description: description, icon: icon, hasCollectionSet: hasCollectionSet
        )
    }
}

struct NewInventorySheet: View {
    private enum Field {
        case name, currency, description
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: NewInventoryForm
    @State private var submission = Submission()
    private let service: any InventoryService
    private let start: NewInventoryForm
    private let onCreated: (Inventory) -> Void

    init(_ service: any InventoryService, currency: String, onCreated: @escaping (Inventory) -> Void) {
        self.service = service
        self.onCreated = onCreated
        start = NewInventoryForm(currency: currency)
        _form = State(initialValue: start)
    }

    var body: some View {
        SheetPage(
            title: .Shell.newInventory, isBusy: submission.isBusy, isEdited: form != start,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Shell.inventoryName, text: $form.name, focus: $focus, .name, next: .currency)
                    .textInputAutocapitalization(.sentences)
                    .accessibilityIdentifier("inventory-name")
                FieldRow(
                    .Shell.currency, text: $form.currency, hint: .Shell.currencyHint, focus: $focus, .currency,
                    next: .description
                )
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityIdentifier("inventory-currency")
                FieldRow(.Shell.description, text: $form.description, focus: $focus, .description)
                    .submitLabel(.done)
                    .accessibilityIdentifier("inventory-description")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
            Section(.Shell.icon) { IconGrid(icon: $form.icon) }
                .listRowBackground(Color.brandSurface)
            Section {
                Toggle(isOn: $form.hasCollectionSet) {
                    Text(.Shell.collectionSet)
                    Text(.Shell.collectionSetHint).foregroundStyle(.brandMuted)
                }
                .tint(Color.accentColor)
                .accessibilityIdentifier("collection-set")
            }
            .listRowBackground(Color.brandSurface)
        } action: {
            MainButton(.Shell.create, isBusy: submission.isBusy, action: create)
                .disabled(form.inventory == nil && !submission.isBusy)
        }
        .onAppear { focus = .name }
        .onChange(of: form, submission.reset)
    }

    private func create() {
        guard let inventory = form.inventory else { return }
        submission.run { [service] in
            try await service.create(inventory)
        } onSuccess: { inventory in
            dismiss()
            onCreated(inventory)
        }
    }
}

/// Pictures to choose from, at first those that the server takes for an inventory. A tap on the chosen one takes it
/// away.
struct IconGrid: View {
    @ScaledMetric private var size: CGFloat = 44
    var icons = NewInventory.icons
    @Binding var icon: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size), spacing: 4)], spacing: 4) {
            ForEach(icons, id: \.self) { icon in
                let isChosen = icon == self.icon
                Button {
                    self.icon = isChosen ? "" : icon
                } label: {
                    Text(verbatim: icon)
                        .font(.title2)
                        .frame(width: size, height: size)
                        .background(isChosen ? AnyShapeStyle(.tint.opacity(0.25)) : AnyShapeStyle(.clear), in: .circle)
                        .overlay { if isChosen { Circle().strokeBorder(.tint, lineWidth: 2) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("icon-\(icon)")
            }
        }
    }
}
