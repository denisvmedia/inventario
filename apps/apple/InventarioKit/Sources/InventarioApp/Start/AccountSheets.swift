import InventarioCore
import SwiftUI

/// The requests of a person who cannot sign in yet.
protocol AccountService: Sendable {
    func register(_ account: NewAccount) async throws -> NewAccount.Status
    func requestPasswordReset(for email: String) async throws
}

extension Connection: AccountService {}

/// A form in a sheet. It cannot be lost to a swipe while a request is under way or something is in it.
private struct SheetPage<ID: Hashable, Fields: View, Action: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    let title: LocalizedStringResource
    let isBusy: Bool
    let isEdited: Bool
    let error: LocalizedStringResource?
    let focus: ID?
    @ViewBuilder let fields: Fields
    @ViewBuilder let action: Action

    var body: some View {
        NavigationStack {
            ActionForm(error: error, focus: focus) {
                fields
            } action: {
                if !isLow { action }
            }
                .frame(maxHeight: .infinity, alignment: .top)
                .background { Color.brandBackground.ignoresSafeArea() }
                .navigationTitle(Text(title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Common.cancel, role: .cancel) { dismiss() }
                            .disabled(isBusy)
                            .accessibilityIdentifier("cancel")
                    }
                    if isLow {
                        ToolbarItem(placement: .confirmationAction) { action.environment(\.isInBar, true) }
                    }
                }
        }
        .interactiveDismissDisabled(isBusy || isEdited)
    }

    /// Whether the navigation bar, a button below the form and the keyboard would leave no room for a field.
    private var isLow: Bool { height == .compact }
}

/// Asks the server for an email with a link to set a new password.
struct ForgotPasswordSheet: View {
    private enum Field {
        case email
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var email: String
    @State private var submission = Submission()
    private let service: any AccountService
    /// The email from the page before.
    private let givenEmail: String
    private let onSent: () -> Void

    init(_ service: any AccountService, email: String, onSent: @escaping () -> Void) {
        self.service = service
        self.onSent = onSent
        givenEmail = email
        _email = State(initialValue: email)
    }

    var body: some View {
        SheetPage(
            title: .Start.forgotPassword, isBusy: submission.isBusy, isEdited: email != givenEmail,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                FieldRow(.Common.email, text: $email, hint: .Start.forgotPasswordHint, focus: $focus, .email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit(send)
                    .accessibilityIdentifier("reset-email")
                if let failure = submission.failure { ErrorRow(failure.text) }
            }
        } action: {
            MainButton(.Common.send, isBusy: submission.isBusy, action: send)
                .disabled(!email.isEmailAddress && !submission.isBusy)
        }
        .onAppear { focus = .email }
        .onChange(of: email, submission.reset)
    }

    private func send() {
        guard email.isEmailAddress else { return }
        submission.run { [service, email] in
            try await service.requestPasswordReset(for: email)
        } onSuccess: {
            onSent()
            dismiss()
        }
    }
}

/// The form for a new account.
struct NewAccountSheet: View {
    private typealias Field = NewAccountForm.Field

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: NewAccountForm
    @State private var problems: Set<Field> = []
    @State private var submission = Submission()
    private let service: any AccountService
    private let onCreated: (NewAccount.Status, String) -> Void

    init(
        _ service: any AccountService, endpoint: Endpoint, email: String,
        onCreated: @escaping (NewAccount.Status, String) -> Void
    ) {
        self.service = service
        self.onCreated = onCreated
        _form = State(initialValue: NewAccountForm(endpoint: endpoint, email: email))
    }

    var body: some View {
        SheetPage(
            title: .Start.createAccount, isBusy: submission.isBusy, isEdited: form.isEdited, error: error,
            focus: focus
        ) {
            Section { person }
            Section {
                invitation
                if let invitationError { ErrorRow(invitationError) }
            }
            if let failure = submission.failure, refused == nil { Section { ErrorRow(failure.text) } }
        } action: {
            MainButton(.Start.createAccount, isBusy: submission.isBusy, action: create)
                .disabled(form.account == nil && !submission.isBusy)
        }
        .onAppear { focus = .name }
        .onChange(of: focus) { problems = form.problems(in: focus) }
        .onChange(of: refused) { if let refused { focus = refused } }
        .task(id: form) { await typed() }
    }

    /// The error to show. The one of the field that has the focus comes first, because the person is correcting it.
    private var error: LocalizedStringResource? {
        let ofFocus = switch focus {
        case .email: emailError
        case .password: passwordError
        case .invitation: invitationError
        default: LocalizedStringResource?.none
        }
        return ofFocus ?? emailError ?? passwordError ?? invitationError ?? submission.failure?.text
    }

    /// The field that the server has refused.
    private var refused: Field? { NewAccountForm.field(of: submission.failure) }

    private var emailError: LocalizedStringResource? { problems.contains(.email) ? .Common.emailError : nil }

    private var passwordError: LocalizedStringResource? {
        if problems.contains(.password), let problem = form.passwordProblem { return problem.text }
        return refused == .password ? submission.failure?.text : nil
    }

    private var invitationError: LocalizedStringResource? {
        if problems.contains(.invitation) { return .Common.inviteLinkError }
        return refused == .invitation ? submission.failure?.text : nil
    }

    @ViewBuilder private var person: some View {
        FieldRow(.Start.yourName, text: $form.name, focus: $focus, .name, next: .email)
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .accessibilityIdentifier("new-name")
        FieldRow(.Common.email, text: $form.email, focus: $focus, .email, next: .password)
            .keyboardType(.emailAddress)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("new-email")
        if let emailError { ErrorRow(emailError) }
        PasswordRow(
            $form.password, hint: passwordError == nil ? .Common.passwordRules : nil, focus: $focus, .password,
            next: .invitation
        )
        .textContentType(.newPassword)
        if let passwordError { ErrorRow(passwordError) }
    }

    private var invitation: some View {
        FieldRow(
            .Common.inviteLink, text: $form.invitation, hint: .Start.inviteLinkOptional, focus: $focus, .invitation
        )
        .keyboardType(.URL)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .submitLabel(.go)
        .onSubmit(create)
        .accessibilityIdentifier("invitation")
    }

    /// A corrected text loses its problem at once. A new problem waits for a pause, because a text that is being typed
    /// is not wrong yet.
    private func typed() async {
        submission.reset()
        problems.formIntersection(form.problems)
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        problems = form.problems(in: focus)
    }

    private func create() {
        problems = form.problems
        guard let account = form.account else { return }
        submission.run { [service] in
            try await service.register(account)
        } onSuccess: { [email = form.email] status in
            onCreated(status, email)
            dismiss()
        }
    }
}
