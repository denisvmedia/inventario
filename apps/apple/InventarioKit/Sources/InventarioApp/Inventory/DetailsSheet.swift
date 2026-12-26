import InventarioCore
import SwiftUI

/// What is in the form for the name, the description and the picture of an inventory.
struct DetailsForm: Equatable {
    var name: String {
        didSet { name = name.cut(to: NewInventory.longestName) }
    }
    var description: String {
        didSet { description = description.cut(to: NewInventory.longestDescription) }
    }
    /// Blank for none.
    var icon: String

    init(_ inventory: Inventory) {
        name = inventory.name
        description = inventory.description
        icon = inventory.icon
    }

    /// Nil while the form cannot be sent.
    var details: InventoryDetails? { InventoryDetails(name: name, description: description, icon: icon) }
}

struct DetailsSheet: View {
    private enum Field {
        case name, description
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: DetailsForm
    @State private var submission = Submission()
    private let start: DetailsForm
    private let service: any InventorySettingsService
    private let inventory: Inventory
    private let onSaved: (Inventory) -> Void

    init(_ service: any InventorySettingsService, inventory: Inventory, onSaved: @escaping (Inventory) -> Void) {
        self.service = service
        self.inventory = inventory
        self.onSaved = onSaved
        start = DetailsForm(inventory)
        _form = State(initialValue: start)
    }

    var body: some View {
        SheetPage(
            title: .Settings.inventorySettings, isBusy: submission.isBusy, isEdited: form != start,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Shell.inventoryName, text: $form.name, focus: $focus, .name, next: .description)
                    .textInputAutocapitalization(.sentences)
                    .accessibilityIdentifier("inventory-name")
                FieldRow(.Shell.description, text: $form.description, focus: $focus, .description)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(.done)
                    .accessibilityIdentifier("inventory-description")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
            Section { IconGrid(icon: $form.icon) } header: { SectionName(.Shell.icon) }
                .listRowBackground(Color.brandSurface)
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: save)
                .disabled((form.details == nil || form == start) && !submission.isBusy)
        }
        .onChange(of: form, submission.reset)
    }

    private func save() {
        guard let details = form.details else { return }
        submission.run { [service, inventory] in
            try await service.save(details, of: inventory)
        } onSuccess: { new in
            dismiss()
            onSaved(new)
        }
    }
}
