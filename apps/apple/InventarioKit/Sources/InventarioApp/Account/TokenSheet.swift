import InventarioCore
import SwiftUI

/// Creates an access token, and then shows its secret. The server gives the secret only once, so the sheet stays until
/// the person closes it.
struct TokenSheet: View {
    @State private var needs: PageLoader<TokenNeeds>
    @State private var secret: TokenSecret?
    private let service: any TokenService
    private let inventories: [Inventory]
    private let delivery: Inventory?
    private let onCreated: () -> Void

    init(
        _ service: any TokenService, inventories: [Inventory], delivery: Inventory? = nil,
        onCreated: @escaping () -> Void
    ) {
        self.service = service
        self.inventories = inventories
        self.delivery = delivery
        self.onCreated = onCreated
        _needs = State(initialValue: PageLoader { try await TokenNeeds(of: service) })
    }

    var body: some View {
        if let secret {
            TokenSecretPage(secret: secret, delivery: delivery != nil)
        } else if let needs = needs.value {
            TokenFormPage(service: service, needs: needs, inventories: inventories, delivery: delivery) { new in
                secret = new
                onCreated()
            }
        } else {
            SheetPage(
                title: delivery == nil ? .Account.createToken : .Delivery.deliveryToken,
                isBusy: false, isEdited: false, error: nil, focus: Int?.none
            ) {
                if let failure = needs.failure {
                    FailureRow(failure) { Task { await needs.load() } }.listRowBackground(Color.brandSurface)
                } else {
                    ProgressLine().listRowBackground(Color.clear)
                }
            } action: {
                EmptyView()
            }
            .task { await needs.load() }
        }
    }
}

private struct TokenFormPage: View {
    private typealias Field = TokenForm.Field

    @FocusState private var focus: Field?
    @State private var form: TokenForm
    @State private var submission = Submission()
    private let service: any TokenService
    private let inventories: [Inventory]
    private let delivery: Inventory?
    private let onCreated: (TokenSecret) -> Void

    init(
        service: any TokenService, needs: TokenNeeds, inventories: [Inventory], delivery: Inventory?,
        onCreated: @escaping (TokenSecret) -> Void
    ) {
        self.service = service
        self.inventories = inventories
        self.delivery = delivery
        self.onCreated = onCreated
        _form = State(initialValue: TokenForm(needs, delivery: delivery))
    }

    var body: some View {
        SheetPage(
            title: delivery == nil ? .Account.createToken : .Delivery.deliveryToken,
                isBusy: submission.isBusy, isEdited: form.isEdited,
            error: submission.failure?.accountText, focus: focus
        ) {
            Section {
                FieldRow(.Account.tokenName, text: $form.name, focus: $focus, .name)
                    .submitLabel(.done)
                    .accessibilityIdentifier("token-name")
            }
            Section {
                if let delivery {
                    Text(.Account.tokenIntake)
                    Text(verbatim: delivery.name)
                } else {
                    Picker(.Account.tokenScope, selection: $form.scope) {
                        ForEach(TokenScope.allCases, id: \.self) { Text($0.title) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .accessibilityIdentifier("token-scope")
                    if form.scope == .intake { inventory }
                }
            } header: {
                SectionName(.Account.tokenScope)
            }
            .listRowBackground(Color.brandSurface)
            Section {
                Toggle(.Account.tokenExpiry, isOn: $form.hasEnd)
                    .tint(Color.accentColor)
                    .accessibilityIdentifier("token-ends")
                if form.hasEnd {
                    // Only VoiceOver reads the name.
                    DatePicker(
                        .Account.tokenLastDay, selection: $form.lastDay, in: Date.now..., displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .accessibilityIdentifier("token-end")
                }
            }
            .listRowBackground(Color.brandSurface)
            Section {
                proof
                if let failure = submission.failure, refused == nil { ErrorRow(failure.accountText) }
            }
        } action: {
            MainButton(.Shell.create, isBusy: submission.isBusy, action: create)
                .disabled(form.token == nil && !submission.isBusy)
        }
        .onAppear {
            focus = .name
            if delivery == nil, inventories.count == 1 { form.inventory = inventories.first?.id }
        }
        .onChange(of: form, submission.reset)
        .onChange(of: refused) { if let refused { focus = refused } }
    }

    private var inventory: some View {
        Picker(.Account.tokenInventory, selection: $form.inventory) {
            if form.inventory == nil { Text(.Shell.chooseGroup).tag(Inventory.ID?.none) }
            ForEach(inventories) { Text(verbatim: $0.name).tag(Optional($0.id)) }
        }
        .accessibilityIdentifier("token-inventory")
    }

    @ViewBuilder private var proof: some View {
        if form.needs.password {
            PasswordRow(
                $form.password, name: .Account.currentPassword, focus: $focus, .password,
                next: form.needs.code ? .code : nil
            )
            .textContentType(.password)
            if refused == .password, let failure = submission.failure { ErrorRow(failure.accountText) }
        }
        if form.needs.code {
            CodeRow(name: .Account.verificationCode, code: $form.code, focus: $focus, id: .code, acceptsBackup: true)
            if refused == .code, let failure = submission.failure { ErrorRow(failure.accountText) }
        }
    }

    private var refused: Field? { form.field(of: submission.failure) }

    private func create() {
        guard let token = form.token else { return }
        submission.run { [service, form] in
            try await form.send(token, to: service)
        } onSuccess: { answer in
            switch answer {
            case .created(let secret): onCreated(secret)
            case .needsMore(let needs):
                let isNewCode = needs.code && !form.needs.code
                form.needs = needs
                focus = isNewCode ? .code : .password
            }
        }
    }
}

private struct TokenSecretPage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirming = false
    let secret: TokenSecret
    let delivery: Bool

    var body: some View {
        OncePage(title: .Account.apiToken, button: .Common.close, onClose: close) {
            Section { NoticeRow(.Account.tokenOnce) }
            Section {
                SecretRow(
                    name: .Account.apiToken, secret: delivery ? "Authorization: Bearer " + secret.text : secret.text,
                    onCopy: { copied = true }
                )
            }
        }
        .alert(Text(.Account.leaveToken), isPresented: $confirming) {
            Button(.Account.leave, role: .destructive) { dismiss() }
            Button(.Common.cancel, role: .cancel) {}
        } message: {
            Text(.Account.leaveTokenHint)
        }
    }

    private func close() {
        if copied { dismiss() } else { confirming = true }
    }
}
