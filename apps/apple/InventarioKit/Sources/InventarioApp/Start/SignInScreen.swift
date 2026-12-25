import InventarioCore
import SwiftUI

/// The texts of the sign-in that differ between the two kinds of accounts.
public struct SignInTexts {
    let intro: LocalizedStringResource?
    let email: LocalizedStringResource

    /// `intro` says which account is meant, and `email` is the name of the field.
    public init(intro: LocalizedStringResource?, email: LocalizedStringResource) {
        self.intro = intro
        self.email = email
    }

    static let inventory = SignInTexts(intro: nil, email: .Common.email)
}

/// Asks for the email and the password of an account, and for the second step if it has one.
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
    @Environment(\.verticalSizeClass) private var height
    @FocusState private var focus: Field?
    @State private var model: SignInModel
    @State private var request: Request?
    /// The answer to a request. It is shown when the sheet of the request is gone.
    @State private var answer: Notice?
    @State private var notice: Notice?
    /// Counts the times that Return has sent nothing.
    @State private var refusals = 0
    private let connection: Connection
    /// Whether the person was signed in until the server has ended the session.
    private let hasEnded: Bool
    private let offersAccounts: Bool
    private let texts: SignInTexts
    private let findRemedy: (Failure, String) -> Remedy?

    /// `offersAccounts` adds the ways to a new account and to a new password. `remedy` gets a refusal and the email. It
    /// gives what helps, to show below the text of the refusal, or nil when only another try helps.
    public init(
        _ active: Connections.Active, offersAccounts: Bool, texts: SignInTexts,
        remedy: @escaping (Failure, String) -> Remedy?
    ) {
        connection = active.connection
        hasEnded = active.hasEnded
        self.offersAccounts = offersAccounts
        self.texts = texts
        findRemedy = remedy
        _model = State(initialValue: SignInModel(active.connection))
    }

    public var body: some View {
        NavigationStack {
            StartPage {
                ActionForm(error: model.needsCode ? nil : model.failure?.text, focus: focus) {
                    PageHeader(.Start.signIn, text: texts.intro)
                    if hasEnded { Section { NoticeRow(.Common.errorExpired) } }
                    Section { ServerRow(connection.endpoint) }
                    Section { credentials }
                    if offersAccounts && !hasRoom {
                        Section {
                            forgotPassword
                            createAccount
                        }
                        .listRowBackground(Color.brandSurface)
                    }
                } action: {
                    VStack(spacing: 4) {
                        MainButton(.Start.signIn, isBusy: model.isBusy, action: model.signIn)
                            .disabled(!model.canSignIn && !model.isBusy)
                        if offersAccounts && hasRoom { links }
                    }
                }
            }
            // It would be empty, and the keyboard leaves little room.
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: needsCode) { SecondStepScreen(model) }
        }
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
            if hasEnded { LocalizedStringResource.Common.errorExpired.announce() }
        }
        .onChange(of: isCovered, initial: true) {
            if !isCovered { type() }
        }
        .onChange(of: model.isBusy) {
            if !model.isBusy, !model.needsCode { type() }
        }
        .onChange(of: refusals) { focus = nextField }
        .onChange(of: model.needsCode) {
            if !model.needsCode { type() }
        }
    }

    // MARK: Parts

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
        if let failure = model.failure, !model.needsCode {
            ErrorRow(failure.text) { remedy }
        }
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

    /// What helps against the refusal on the screen.
    private var remedy: Remedy? {
        guard !model.needsCode, let failure = model.failure else { return nil }
        return findRemedy(failure, model.email.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var needsCode: Binding<Bool> {
        Binding { model.needsCode } set: { if !$0 { model.cancelSecondStep() } }
    }

    private var isNoticeShown: Binding<Bool> {
        Binding { notice != nil } set: { isShown in
            guard !isShown else { return }
            notice = nil
            type()
        }
    }

    private func showAnswer() {
        (notice, answer) = (answer, nil)
        if notice == nil { type() }
    }

    /// Return takes the focus away, also when nothing was sent because a field is empty.
    private func submit() {
        model.signIn()
        if !model.isBusy { refusals += 1 }
    }

    /// Puts the cursor where the next text goes, unless there is a remedy. The keyboard would cover it.
    private func type() {
        focus = remedy == nil ? nextField : nil
    }

    private var nextField: Field { model.email.isBlank ? .email : .password }
}

extension SignInScreen where Remedy == EmptyView {
    /// The sign-in of a user of the inventories.
    init(_ active: Connections.Active) {
        self.init(active, offersAccounts: true, texts: .inventory) { _, _ in nil }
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
