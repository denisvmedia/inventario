import InventarioCore
import SwiftUI

/// Creates an access token, and then shows its secret. The server gives the secret only once, so the sheet stays until
/// the person closes it.
struct TokenSheet: View {
    @State private var needs: PageLoader<TokenNeeds>
    @State private var secret: TokenSecret?
    private let service: any TokenService
    private let inventories: [Inventory]
    private let onCreated: () -> Void

    init(_ service: any TokenService, inventories: [Inventory], onCreated: @escaping () -> Void) {
        self.service = service
        self.inventories = inventories
        self.onCreated = onCreated
        _needs = State(initialValue: PageLoader {
            async let profile = service.profile()
            async let status = service.twoStepStatus()
            return TokenNeeds(password: try await profile.hasPassword, code: try await status != .off)
        })
    }

    var body: some View {
        if let secret {
            TokenSecretPage(secret: secret)
        } else if let needs = needs.value {
            TokenFormPage(service: service, needs: needs, inventories: inventories) { new in
                secret = new
                onCreated()
            }
        } else {
            SheetPage(
                title: .Account.createToken, isBusy: false, isEdited: false, error: nil, focus: Int?.none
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

/// What the person has to prove before they get a token.
private struct TokenNeeds: Sendable {
    let password: Bool
    let code: Bool
}

private struct TokenFormPage: View {
    private typealias Field = TokenForm.Field

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: TokenForm
    @State private var submission = Submission()
    private let service: any TokenService
    private let inventories: [Inventory]
    private let onCreated: (TokenSecret) -> Void

    init(
        service: any TokenService, needs: TokenNeeds, inventories: [Inventory],
        onCreated: @escaping (TokenSecret) -> Void
    ) {
        self.service = service
        self.inventories = inventories
        self.onCreated = onCreated
        _form = State(initialValue: TokenForm(needsPassword: needs.password, needsCode: needs.code))
    }

    var body: some View {
        SheetPage(
            title: .Account.createToken, isBusy: submission.isBusy, isEdited: form.isEdited,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Account.tokenName, text: $form.name, focus: $focus, .name)
                    .submitLabel(.done)
                    .accessibilityIdentifier("token-name")
            }
            Section {
                Picker(.Account.tokenScope, selection: $form.scope) {
                    ForEach(TokenScope.allCases, id: \.self) { Text($0.title) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .accessibilityIdentifier("token-scope")
                if form.scope == .intake { inventory }
            } header: {
                SectionName(.Account.tokenScope)
            }
            .listRowBackground(Color.brandSurface)
            Section {
                Toggle(.Account.tokenExpiry, isOn: $form.hasEnd).accessibilityIdentifier("token-ends")
                if form.hasEnd {
                    DatePicker(
                        .Account.tokenExpiry, selection: $form.lastDay, in: Date.now..., displayedComponents: .date
                    )
                    .datePickerStyle(.compact)
                    .labelsHidden()
                    .accessibilityIdentifier("token-end")
                }
            }
            .listRowBackground(Color.brandSurface)
            Section {
                proof
                if let failure = submission.failure, refused == nil { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Shell.create, isBusy: submission.isBusy, action: create)
                .disabled(form.token == nil && !submission.isBusy)
        }
        .onAppear {
            focus = .name
            form.inventory = inventories.count == 1 ? inventories.first?.id : nil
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
        if form.needsPassword {
            PasswordRow(
                $form.password, name: .Account.currentPassword, focus: $focus, .password,
                next: form.needsCode ? .code : nil
            )
            .textContentType(.password)
            if refused == .password, let failure = submission.failure { ErrorRow(failure.text) }
        }
        if form.needsCode {
            CodeRow(name: .Account.verificationCode, code: $form.code, focus: $focus, id: .code)
            if refused == .code, let failure = submission.failure { ErrorRow(failure.text) }
        }
    }

    private var refused: Field? { TokenForm.field(of: submission.failure) }

    private func create() {
        guard let token = form.token else { return }
        submission.run { [service] in
            try await service.create(token, calendar: .current)
        } onSuccess: {
            onCreated($0)
        }
    }
}

private struct TokenSecretPage: View {
    @Environment(\.dismiss) private var dismiss
    let secret: TokenSecret

    var body: some View {
        NavigationStack {
            ActionForm(error: nil, focus: Int?.none) {
                Section { NoticeRow(.Account.tokenOnce) }
                Section { SecretRow(name: .Account.apiToken, secret: secret.text) }
            } action: {
                MainButton(.Common.close, isBusy: false) { dismiss() }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .background { Color.brandBackground.ignoresSafeArea() }
            .navigationTitle(Text(.Account.apiToken))
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
    }
}
