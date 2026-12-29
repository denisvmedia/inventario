import InventarioCore
import SwiftUI

/// The texts of the sign-in that differ between the two kinds of accounts.
public struct SignInTexts {
    let hint: LocalizedStringResource?
    let intro: LocalizedStringResource?
    let email: LocalizedStringResource

    /// `intro` says which account is meant, and `email` is the name of the field.
    public init(intro: LocalizedStringResource?, email: LocalizedStringResource, hint: LocalizedStringResource? = nil) {
        self.hint = hint
        self.intro = intro
        self.email = email
    }

    static let inventory = SignInTexts(intro: nil, email: .Common.email)
}

/// Asks for the email and the password of an account, or offers the providers that know the person. Then it asks for
/// the second step if the account has one.
public struct SignInScreen<Remedy: View>: View {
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

    @Environment(\.isCovered) private var isCovered
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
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
    private let texts: SignInTexts
    private let findRemedy: (Failure, String) -> Remedy?
    /// How long after the start an answer of the server still opens the keyboard.
    private let patience: Duration

    /// `offersAccounts` adds the ways to a new account and to a new password, and the providers. `remedy` gets a
    /// refusal and the email. It gives what helps, to show below the text of the refusal, or nil when only another try
    /// helps.
    public init(
        _ active: Connections.Active, offersAccounts: Bool, texts: SignInTexts,
        remedy: @escaping (Failure, String) -> Remedy?
    ) {
        let connection = active.connection
        let model = SignInModel(connection, token: active.secondStep)
        let offer = ProviderOffer { offersAccounts ? try await connection.signInProviders() : [] }
        self.init(active, offersAccounts: offersAccounts, texts: texts, model: model, offer: offer, remedy: remedy)
    }

    /// For tests, which bring a server of their own.
    init(
        _ active: Connections.Active, offersAccounts: Bool, texts: SignInTexts, model: SignInModel,
        offer: ProviderOffer, patience: Duration = .seconds(2), remedy: @escaping (Failure, String) -> Remedy?
    ) {
        connection = active.connection
        hasEnded = active.hasEnded
        scope = active.scope
        self.offersAccounts = offersAccounts
        self.texts = texts
        findRemedy = remedy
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
            begin()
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
        .onChange(of: refusals) { typeNext() }
        .onChange(of: model.needsCode) {
            if !model.needsCode { begin() }
        }
    }

    // MARK: Parts

    private var firstStep: some View {
        StartPage {
            ActionForm(error: failure?.text, focus: focus) {
                PageHeader(.Start.signIn, text: texts.intro)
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
                Section { ServerRow(connection.endpoint) }
                if !typeSize.isAccessibilitySize { providers }
                if model.providerStep == nil { form }
                if let hint = texts.hint {
                    Section {
                        Text(hint).font(.note).foregroundStyle(.brandMuted)
                            .accessibilityIdentifier("sign-in-hint")
                    }
                }
            } action: {
                if model.providerStep == nil {
                    VStack(spacing: 4) {
                        MainButton(.Start.signIn, isBusy: model.isBusy, action: model.signIn)
                            .disabled(!model.canSignIn && !model.isBusy)
                        if offersAccounts && hasRoom { links }
                    }
                }
            }
            // On a small iPad the last account link can end behind the fixed Sign in button.
            // Leave enough scroll content to bring the whole row above the fade.
            .contentMargins(
                .bottom, offersAccounts && width == .regular && typeSize.isAccessibilitySize ? BarSize.button : nil,
                for: .scrollContent
            )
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

    @ViewBuilder private var credentials: some View {
        FieldRow(texts.email, text: $model.email, focus: $focus, .email, next: .password)
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("email")
        PasswordRow($model.password, focus: $focus, .password)
            .textContentType(.password)
            .submitLabel(.go)
            .onSubmit(submit)
        if let failure, model.way == .password { ErrorRow(failure.text) { remedy } }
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
        Button { request = .newPassword } label: {
            Text(.Start.forgotPassword).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("forgot-password")
    }

    private var createAccount: some View {
        Button { request = .newAccount } label: {
            Text(.Start.createAccount).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("create-account")
    }

    /// Whether the links fit below the main button, with the keyboard on the screen. Otherwise they are in the form.
    /// On wide screens keep the links with the fields at all sizes. Moving them between the
    /// form and the footer while text grows replaces the buttons under VoiceOver.
    private var hasRoom: Bool { width == .compact && height == .regular && !typeSize.isAccessibilitySize }

    // MARK: State

    /// What helps against the refusal on the screen.
    private var remedy: Remedy? {
        guard let failure else { return nil }
        return findRemedy(failure, model.email.trimmingCharacters(in: .whitespacesAndNewlines))
    }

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
    /// of the providers. A request for the providers that has failed counts as none, and operators never have one.
    private func begin() {
        // A keyboard would cover the server and account actions when the fields need several lines.
        guard !typeSize.isAccessibilitySize else { return }
        if !model.email.isBlank || !offersAccounts || offer.providers?.isEmpty == true { type() }
    }

    /// Whether something is in front of both steps. A field would take the keyboard away from there.
    private var isBehind: Bool { isCovered || request != nil || notice != nil }

    private var canType: Bool { !isBehind && !model.needsCode && !model.isBusy }

    /// Whether a field of this page has the keyboard. The focus follows a tap only later, so the window has to say it.
    /// The field of the page that goes can still have the keyboard, and it does not count.
    private var hasKeyboard: Bool { UIApplication.shared.keyboardMarks.contains { $0.page == page } }

    /// Puts the cursor where the next text goes, unless there is a remedy. The keyboard would cover it.
    private func type() {
        if remedy == nil { typeNext() } else { (focus, wish) = (nil, nil) }
    }

    private func typeNext() {
        guard canType else { return }
        let field = model.email.isBlank ? Field.email : .password
        (focus, wish) = (field, field)
    }
}

extension SignInScreen where Remedy == EmptyView {
    /// The sign-in of a user of the inventories.
    init(_ active: Connections.Active) {
        self.init(active, offersAccounts: true, texts: .inventory) { _, _ in nil }
    }

    /// For tests, which bring a server of their own.
    init(
        _ active: Connections.Active, offersAccounts: Bool, model: SignInModel, offer: ProviderOffer,
        patience: Duration = .seconds(2)
    ) {
        self.init(
            active, offersAccounts: offersAccounts, texts: .inventory, model: model, offer: offer, patience: patience
        ) { _, _ in nil }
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
