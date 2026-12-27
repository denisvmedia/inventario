import InventarioCore
import SwiftUI

/// What is in the form for the profile.
struct ProfileForm: Equatable {
    var name: String {
        didSet { name = name.cut(to: AccountProfile.longestName) }
    }
    /// Nil is the one that was open last.
    var defaultInventory: Inventory.ID?
    private let start: AccountProfile

    init(_ profile: AccountProfile) {
        start = profile
        name = profile.account.name
        defaultInventory = profile.defaultInventory
    }

    /// The server does not forget the inventory of a person again, so "the one opened last" is a choice only as long
    /// as nothing else was chosen.
    var canChooseLast: Bool { start.defaultInventory == nil }

    var change: ProfileChange {
        ProfileChange(
            name: name == start.account.name ? nil : name,
            defaultInventory: defaultInventory == start.defaultInventory ? nil : defaultInventory
        )
    }

    var isEdited: Bool { change != ProfileChange() }
    var canSave: Bool { isEdited && !name.isBlank }
}

struct ProfileSheet: View {
    private enum Field {
        case name
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: ProfileForm
    @State private var submission = Submission()
    private let person: Person
    private let inventories: [Inventory]
    private let onSaved: () -> Void

    init(_ person: Person, profile: AccountProfile, inventories: [Inventory], onSaved: @escaping () -> Void) {
        self.person = person
        self.inventories = inventories
        self.onSaved = onSaved
        _form = State(initialValue: ProfileForm(profile))
    }

    var body: some View {
        SheetPage(
            title: .Account.editProfile, isBusy: submission.isBusy, isEdited: form.isEdited,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Start.yourName, text: $form.name, focus: $focus, .name)
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .accessibilityIdentifier("name")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
            Section {
                Picker(.Account.defaultInventory, selection: $form.defaultInventory) {
                    if form.canChooseLast { Text(.Account.lastOpened).tag(Inventory.ID?.none) }
                    ForEach(inventories) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityIdentifier("default-inventory")
            } header: {
                SectionName(.Account.defaultInventory)
            }
            .listRowBackground(Color.brandSurface)
        } action: {
            MainButton(.Common.save, isBusy: submission.isBusy, action: save)
                .disabled(!form.canSave && !submission.isBusy)
        }
        .onChange(of: form, submission.reset)
    }

    private func save() {
        guard form.canSave else { return }
        submission.run { [person, change = form.change] in
            try await person.save(change)
        } onSuccess: {
            dismiss()
            onSaved()
        }
    }
}
