import InventarioCore
import SwiftUI

/// Asks for the name of the inventory and for the password before the inventory is deleted for everybody.
struct DeleteInventorySheet: View {
    private enum Field {
        case name, password
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var name = ""
    @State private var password = ""
    @State private var isChoosingPassword = false
    @State private var submission = Submission()
    /// Only a new answer of the server says whether the account has a password.
    @State private var loader: PageLoader<AccountProfile>
    private let service: any InventorySettingsService
    private let person: any PersonService
    private let inventory: Inventory
    private let unsent: Int
    private let reload: () async -> Void
    private let onDeleted: () -> Void

    /// `unsent` files have not arrived in the inventory yet. `reload` asks for the inventory again, because somebody
    /// else has renamed it.
    init(
        _ service: any InventorySettingsService, person: any PersonService, inventory: Inventory, unsent: Int,
        reload: @escaping () async -> Void, onDeleted: @escaping () -> Void
    ) {
        self.service = service
        self.person = person
        self.inventory = inventory
        self.unsent = unsent
        self.reload = reload
        self.onDeleted = onDeleted
        _loader = State(initialValue: PageLoader { try await person.profile() })
    }

    var body: some View {
        SheetPage(
            title: .Inventory.deleteInventory, isBusy: submission.isBusy, isEdited: !name.isEmpty || !password.isEmpty,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                NoticeRow(
                    .Inventory.deleteInventoryConfirmation(inventory.name),
                    detail: unsent > 0 ? .Shell.unsentFilesDeleted(unsent) : nil
                )
            }
            Section {
                if let profile = loader.value {
                    if profile.hasPassword { fields } else { withoutPassword }
                } else if let failure = loader.failure {
                    FailureRow(failure) { Task { await loader.load() } }.listRowBackground(Color.brandSurface)
                } else {
                    ProgressLine().listRowBackground(Color.clear)
                }
            }
        } action: {
            MainButton(.Common.delete, isBusy: submission.isBusy, action: delete)
                .tint(.brandDanger)
                .disabled(!isFilled && !submission.isBusy)
        }
        // No field takes the keyboard by itself: it would cover what the deletion does.
        .task { await loader.load() }
        .onChange(of: [name, password]) { submission.reset() }
        .onChange(of: refused) { if let refused { focus = refused } }
        .sheet(isPresented: $isChoosingPassword) {
            if let profile = loader.value {
                PasswordSheet(person, profile: profile) { Task { await loader.load() } }
            }
        }
    }

    @ViewBuilder private var fields: some View {
        FieldRow(
            .Shell.inventoryName, text: $name, hint: .Inventory.confirmNameHint(inventory.name), focus: $focus, .name,
            next: .password
        )
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .accessibilityIdentifier("confirm-name")
        if refused == .name, let failure = submission.failure { ErrorRow(failure.text) }
        PasswordRow($password, focus: $focus, .password)
            .textContentType(.password)
            .submitLabel(.done)
        if refused != .name, let failure = submission.failure { ErrorRow(failure.text) }
    }

    /// The server never deletes an inventory without a password.
    @ViewBuilder private var withoutPassword: some View {
        NoticeRow(.Inventory.deleteNeedsPassword)
        PageRow(.Account.changePassword, symbol: "key", hasPage: false) { isChoosingPassword = true }
            .listRowBackground(Color.brandSurface)
            .accessibilityIdentifier("change-password")
    }

    private var isFilled: Bool { loader.value?.hasPassword == true && !name.isBlank && !password.isEmpty }

    private var refused: Field? {
        switch submission.failure {
        case .invalidFields: .name
        case .wrongPassword: .password
        default: nil
        }
    }

    private func delete() {
        guard isFilled else { return }
        submission.run { [service, reload, inventory, name, password] in
            guard inventory.hasName(name) else { throw Failure.invalidFields }
            do {
                try await service.delete(inventory, password: Secret(password))
            } catch Failure.invalidFields {
                await reload()
                throw Failure.invalidFields
            }
        } onSuccess: {
            onDeleted()
            dismiss()
        }
    }
}
