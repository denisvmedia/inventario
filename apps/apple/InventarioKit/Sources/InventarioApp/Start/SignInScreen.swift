import InventarioCore
import SwiftUI

/// Asks for the email and the password of an account, or offers the providers that know the person. Then it asks for
/// the second step if the account has one.
public struct SignInScreen: View {
    private enum Field {
        case email, password
    }

    private enum Request: Identifiable {
        case newPassword, newAccount

        var id: Self { self }
    }

    /// What the person reads after a request.
    fileprivate enum Notice {
        case resetLinkSent
        case newAccount(NewAccount.Status)
    }

    @Environment(\.changeServer) private var changeServer
    @Environment(\.isCovered) private var isCovered
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    /// The admin app has none.
    @Environment(Uploads.self) private var uploads: Uploads?
    @FocusState private var focus: Field?
    /// The field that is about to get the keyboard.
    @State private var wish: Field?
    @Namespace private var page
    @State private var model: SignInModel
    @State private var offer: ProviderOffer
    @State private var web = ProviderSheet()
    @State private var request: Request?
    /// The answer to a request. It is shown when the sheet of the request is gone.
    @State private var answer: Notice?
    @State private var notice: Notice?
    /// Counts the times that Return has sent nothing.
    @State private var refusals = 0
    /// When the page has come.
    @State private var start: ContinuousClock.Instant?
    private let connection: Connection
    /// Whether the person was signed in until the server has ended the session.
    private let hasEnded: Bool
    /// The files of this scope wait for the next sign-in.
    private let scope: String
    private let offersAccounts: Bool
    /// How long after the start an answer of the server still opens the keyboard.
    private let patience: Duration

    /// `offersAccounts` adds the ways to a new account and to a new password, and the providers.
    public init(_ active: Connections.Active, offersAccounts: Bool) {
        let connection = active.connection
        let model = SignInModel(connection, token: active.secondStep)
        self.init(active, offersAccounts: offersAccounts, model: model, offer: ProviderOffer {
            offersAccounts ? try await connection.signInProviders() : []
        })
    }

    /// For tests, which bring a server of their own.
    init(
        _ active: Connections.Active, offersAccounts: Bool, model: SignInModel, offer: ProviderOffer,
        patience: Duration = .seconds(2)
    ) {
        connection = active.connection
        hasEnded = active.hasEnded
        scope = active.scope
        self.offersAccounts = offersAccounts
        self.patience = patience
        _model = State(initialValue: model)
        _offer = State(initialValue: offer)
    }

    public var body: some View {
        // The second step takes the place of the first. After a visit to a provider, a page that is pushed gets a back
        // button beside "Cancel", although the page hides it.
        NavigationStack {
            if model.needsCode {
                SecondStepScreen(model)
                    .environment(\.isCovered, isBehind)
                    .transition(.move(edge: .trailing))
            } else {
                firstStep.transition(.move(edge: .leading))
            }
        }
        .animation(.default, value: model.needsCode)
        .sheet(item: $request, onDismiss: showAnswer) { request in
            switch request {
            case .newPassword: ForgotPasswordSheet(connection, email: model.email) { answer = .resetLinkSent }
            case .newAccount:
                NewAccountSheet(connection, endpoint: connection.endpoint, email: model.email) { status, email in
                    model.email = email
                    answer = .newAccount(status)
                }
            }
        }
        .alert(notice?.title ?? Text(verbatim: ""), isPresented: isNoticeShown, presenting: notice) { _ in
            Button(.Common.close, role: .close) {}
        } message: {
            $0.message
        }
        .onAppear {
            start = start ?? .now
            if hasEnded { LocalizedStringResource.Common.errorExpired.announce() }
        }
        // The system ends a request some time after the app has left the screen.
        .task(id: scenePhase == .background) {
            if scenePhase != .background { await offer.follow() }
        }
        .insists(on: $wish, in: page)
        .onChange(of: canType) {
            if !canType { wish = nil }
        }
        .onChange(of: offer.providers) {
            // The answer can take a while. It does not take the keyboard away from a field that the person has tapped,
            // and after some time nobody expects that the keyboard opens by itself.
            guard let start, .now - start < patience, wish == nil, !hasKeyboard else { return }
            withAnimation { begin() }
        }
        .onChange(of: isCovered) { begin() }
        .onChange(of: model.isBusy) {
            if !model.isBusy, !model.needsCode, model.way == .password { type() }
        }
        .onChange(of: refusals) { type() }
        .onChange(of: model.needsCode) {
            if !model.needsCode { begin() }
        }
    }

    // MARK: Parts

    private var firstStep: some View {
        StartPage {
            ActionForm(error: failure?.text, focus: focus) {
                PageHeader(.Start.signIn)
                if hasEnded {
                    let waiting = uploads?.waiting(in: scope) ?? 0
                    Section {
                        NoticeRow(
                            .Common.errorExpired, detail: waiting == 0 ? nil : .Uploads.filesWaitForSignIn(waiting)
                        )
                    }
                }
                // At a very large text size, the server alone fills the screen of a small iPhone.
                if typeSize.isAccessibilitySize { providers }
                Section { server }
                if !typeSize.isAccessibilitySize { providers }
                if model.providerStep == nil { form }
            } action: {
                if model.providerStep == nil {
                    VStack(spacing: 4) {
                        MainButton(.Start.signIn, isBusy: model.isBusy, action: model.signIn)
                            .disabled(!model.canSignIn && !model.isBusy)
                        if offersAccounts && hasRoom { links }
                    }
                }
            }
        }
        // It would be empty, and the keyboard leaves little room.
        .toolbarVisibility(.hidden, for: .navigationBar)
    }

    @ViewBuilder private var providers: some View {
        if let step = model.providerStep {
            Section { ProviderProgress(step: step, cancel: model.cancelProvider) }
        } else if let providers = offer.providers, !providers.isEmpty {
            Section {
                ProviderButtons(providers: providers, isBusy: model.isBusy, signIn: signIn)
                    .allowsHitTesting(offer.takesTaps)
            }
            // The buttons have no card that it could be a part of. Below a field, the row needs no space at the top.
            if let failure, model.way == .provider { Section { ErrorRow(failure.text).padding(.top, 12) } }
        }
    }

    @ViewBuilder private var form: some View {
        Section { credentials }
        if offersAccounts && !hasRoom {
            Section {
                forgotPassword
                createAccount
            }
            .listRowBackground(Color.brandSurface)
        }
    }

    private var server: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(.Start.serverAddress)
                    .font(.fieldName)
                    .foregroundStyle(.brandMuted)
                Text(verbatim: connection.endpoint.label)
                    .accessibilityIdentifier("server")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { changeServer() } label: { Text(.Start.changeServer).multilineTextAlignment(.leading) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("change-server")
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.brandSurface)
    }

    @ViewBuilder private var credentials: some View {
        FieldRow(.Common.email, text: $model.email, focus: $focus, .email, next: .password)
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("email")
        PasswordRow($model.password, focus: $focus, .password)
            .textContentType(.password)
            .submitLabel(.go)
            .onSubmit(submit)
        if let failure, model.way == .password { ErrorRow(failure.text) }
    }

    private var links: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                forgotPassword
                Spacer()
                createAccount
            }
            VStack(spacing: 0) {
                forgotPassword
                createAccount
            }
        }
        .frame(minHeight: 44)
    }

    private var forgotPassword: some View {
        Button(.Start.forgotPassword) { request = .newPassword }
            .accessibilityIdentifier("forgot-password")
    }

    private var createAccount: some View {
        Button(.Start.createAccount) { request = .newAccount }
            .accessibilityIdentifier("create-account")
    }

    /// Whether the links fit below the main button, with the keyboard on the screen. Otherwise they are in the form.
    private var hasRoom: Bool { height == .regular && !typeSize.isAccessibilitySize }

    // MARK: State

    /// The second step shows its own.
    private var failure: Failure? { model.needsCode ? nil : model.failure }

    private var isNoticeShown: Binding<Bool> {
        Binding { notice != nil } set: { isShown in
            guard !isShown else { return }
            notice = nil
            begin()
        }
    }

    private func showAnswer() {
        (notice, answer) = (answer, nil)
        if notice == nil { begin() }
    }

    private func signIn(with provider: SignInProvider) {
        focus = nil
        model.signIn(with: provider, in: web)
    }

    /// Return takes the focus away, also when nothing was sent because a field is empty.
    private func submit() {
        model.signIn()
        if !model.isBusy { refusals += 1 }
    }

    /// Opens the keyboard when no provider is known, or an email is there already. Otherwise it could hide the buttons
    /// of the providers. A request for the providers that has failed counts as none.
    private func begin() {
        if !model.email.isBlank || offer.providers?.isEmpty == true { type() }
    }

    /// Whether something is in front of both steps. A field would take the keyboard away from there.
    private var isBehind: Bool { isCovered || request != nil || notice != nil }

    private var canType: Bool { !isBehind && !model.needsCode && !model.isBusy }

    /// Whether a field of this page has the keyboard. The focus follows a tap only later, so the window has to say it.
    /// The field of the page that goes can still have the keyboard, and it does not count.
    private var hasKeyboard: Bool { UIApplication.shared.keyboardMarks.contains { $0.page == page } }

    /// Puts the cursor where the next text goes.
    private func type() {
        guard canType else { return }
        let field = model.email.isBlank ? Field.email : .password
        (focus, wish) = (field, field)
    }
}

extension SignInScreen.Notice {
    var title: Text {
        switch self {
        case .resetLinkSent: Text(.Start.forgotPassword)
        case .newAccount: Text(.Start.createAccount)
        }
    }

    var message: Text {
        switch self {
        case .resetLinkSent: Text(.Start.resetLinkSent)
        case .newAccount(.active): Text(.Start.accountReady)
        case .newAccount(.needsApproval): Text(.Start.accountNeedsApproval)
        case .newAccount(.needsEmail): Text(.Start.accountNeedsEmail)
        }
    }
}
