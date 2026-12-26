import InventarioCore
import SwiftUI

/// Asks for the email and the password of an account, and for the second step if it has one.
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
    @Environment(\.verticalSizeClass) private var height
    /// The admin app has none.
    @Environment(Uploads.self) private var uploads: Uploads?
    @FocusState private var focus: Field?
    /// The field that is about to get the keyboard.
    @State private var wish: Field?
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
    /// The files of this scope wait for the next sign-in.
    private let scope: String
    private let offersAccounts: Bool

    /// `offersAccounts` adds the ways to a new account and to a new password.
    public init(_ active: Connections.Active, offersAccounts: Bool) {
        connection = active.connection
        hasEnded = active.hasEnded
        scope = active.scope
        self.offersAccounts = offersAccounts
        _model = State(initialValue: SignInModel(active.connection))
    }

    public var body: some View {
        NavigationStack {
            StartPage {
                ActionForm(error: model.needsCode ? nil : model.failure?.text, focus: focus) {
                    PageHeader(.Start.signIn)
                    if hasEnded {
                        let waiting = uploads?.waiting(in: scope) ?? 0
                        Section {
                            NoticeRow(
                                .Common.errorExpired, detail: waiting == 0 ? nil : .Uploads.filesWaitForSignIn(waiting)
                            )
                        }
                    }
                    Section { server }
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
            .navigationDestination(isPresented: needsCode) {
                SecondStepScreen(model).environment(\.isCovered, isBehind)
            }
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
        .insists(on: $wish)
        .onChange(of: canType) {
            if !canType { wish = nil }
        }
        .onChange(of: model.isBusy) {
            if !model.isBusy, !model.needsCode { type() }
        }
        .onChange(of: refusals) { type() }
        .onChange(of: model.needsCode) {
            if !model.needsCode { type() }
        }
    }

    // MARK: Parts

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
        if let failure = model.failure, !model.needsCode { ErrorRow(failure.text) }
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

    /// Whether something is in front of both steps. A field would take the keyboard away from there.
    private var isBehind: Bool { isCovered || request != nil || notice != nil }

    private var canType: Bool { !isBehind && !model.needsCode && !model.isBusy }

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
