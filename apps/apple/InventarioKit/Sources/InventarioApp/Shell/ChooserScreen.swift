import InventarioCore
import SwiftUI

/// The inventories of the person while none is open: after the first sign-in with several, after the open one is gone,
/// and for an account that has none.
struct ChooserScreen: View {
    @State private var form: InventoryForm?
    let home: Home
    /// Why there is no list.
    let failure: Failure?

    var body: some View {
        NavigationStack {
            List {
                if let failure {
                    FailureRow(failure) { Task { await home.retry() } }
                        .listRowBackground(Color.clear)
                } else if home.inventories.isEmpty {
                    EmptyState(Text(.Shell.noGroups), symbol: "shippingbox")
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(home.inventories) { inventory in
                            InventoryRow(inventory: inventory, isOpen: false) { home.open(inventory) }
                        }
                    }
                    .listRowBackground(Color.brandSurface)
                }
                if failure == nil {
                    Section { InventoryFormButtons(form: $form) }
                        .listRowBackground(Color.brandSurface)
                }
                Section {
                    ChangeServerButton()
                    SignOutButton()
                } header: {
                    PersonHeader(account: home.account)
                }
                .listRowBackground(Color.brandSurface)
            }
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .scrollContentBackground(.hidden)
            .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
            .refreshable { await home.load() }
            // Without a list, the first row says what is wrong.
            .navigationTitle(home.inventories.isEmpty ? Text(verbatim: "") : Text(.Shell.chooseGroup))
            .toolbarTitleDisplayMode(home.inventories.isEmpty ? .inline : .large)
        }
        .inventoryForms($form, home: home)
    }
}

/// Who is signed in.
struct PersonHeader: View {
    let account: Account

    var body: some View {
        HStack(spacing: 12) {
            InitialsBadge(account: account, size: 40)
            VStack(alignment: .leading) {
                Text(verbatim: account.displayName).font(.headline).foregroundStyle(Color.primary)
                if account.displayName != account.email {
                    // On two lines, some languages add a hyphen, which is not a part of the address.
                    Text(verbatim: account.email)
                        .font(.subheadline)
                        .foregroundStyle(.brandMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

/// An inventory with its currency, and whether the person can only look.
struct InventoryRow: View {
    let inventory: Inventory
    let isOpen: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                if inventory.icon.isEmpty {
                    Image(systemName: "shippingbox").foregroundStyle(.tint).frame(minWidth: 32)
                } else {
                    Text(verbatim: inventory.icon).font(.title2).frame(minWidth: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: inventory.name).foregroundStyle(.primary)
                    Text(verbatim: details).font(.subheadline).foregroundStyle(.brandMuted)
                }
                Spacer(minLength: 0)
                if isOpen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("inventory-\(inventory.name)")
    }

    private var details: String {
        inventory.canWrite ? inventory.currency : "\(inventory.currency) · \(String(localized: .Shell.readOnly))"
    }
}
