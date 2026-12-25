import InventarioCore
import SwiftUI

/// The inventories of the person while one is open, and the way to the settings.
struct InventoriesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var form: InventoryForm?
    let home: Home

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(home.inventories) { inventory in
                        InventoryRow(inventory: inventory, isOpen: inventory.id == home.workspace?.inventory.id) {
                            dismiss()
                            home.open(inventory)
                        }
                    }
                } header: {
                    VStack(spacing: 8) {
                        PersonHeader(account: home.account).frame(maxWidth: .infinity, alignment: .leading)
                        HomeProgress(home: home)
                    }
                    .textCase(nil)
                    .padding(.bottom, 8)
                }
                .listRowBackground(Color.brandSurface)
                Section { InventoryFormButtons(form: $form) }
                    .listRowBackground(Color.brandSurface)
                if home.workspace != nil {
                    Section {
                        Button(.Shell.settings, systemImage: "gearshape") {
                            dismiss()
                            home.openSettings()
                        }
                        .accessibilityIdentifier("settings")
                    }
                    .listRowBackground(Color.brandSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .refreshable { await home.load() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.accessibilityIdentifier("close-inventories")
                }
            }
        }
        .inventoryForms($form, home: home)
    }
}

/// The two ways to one more inventory.
enum InventoryForm: String, Identifiable {
    case new, join

    var id: Self { self }
}

struct InventoryFormButtons: View {
    @Binding var form: InventoryForm?

    var body: some View {
        Button(.Shell.newInventory, systemImage: "plus") { form = .new }
            .accessibilityIdentifier("new-inventory")
        Button(.Shell.joinInventory, systemImage: "envelope.open") { form = .join }
            .accessibilityIdentifier("join-inventory")
    }
}

extension View {
    /// Shows the forms of `InventoryFormButtons`.
    func inventoryForms(_ form: Binding<InventoryForm?>, home: Home) -> some View {
        sheet(item: form) { kind in
            switch kind {
            case .new:
                NewInventorySheet(home.service, currency: home.usualCurrency) { inventory in
                    Task { await home.created(inventory) }
                }
            case .join:
                JoinSheet(home.service, endpoint: home.active.connection.endpoint) {
                    Task { await home.joined() }
                }
            }
        }
    }
}
