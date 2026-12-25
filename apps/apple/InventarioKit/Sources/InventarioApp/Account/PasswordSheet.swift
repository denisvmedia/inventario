import InventarioCore
import SwiftUI

/// What is in the form for another password.
struct PasswordForm: Equatable, Confidential {
    enum Field: Hashable {
        case old, new
    }

    /// Whether the account has a password that the person has to know.
    let hasOld: Bool
    var old = ""
    /// It is never cut: the person would not notice, and could not sign in with it later.
    var new = ""

    var problem: Failure? { NewPassword.problem(new) }
    var isEdited: Bool { !old.isEmpty || !new.isEmpty }
    var isComplete: Bool { (!hasOld || !old.isEmpty) && !new.isEmpty && problem == nil }

    /// The field that an answer of the server is about, or nil if it is about none.
    static func field(of failure: Failure?) -> Field? {
        if failure?.isAboutNewPassword == true { return .new }
        return failure == .wrongPassword ? .old : nil
    }
}

struct PasswordSheet: View {
    private typealias Field = PasswordForm.Field

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form: PasswordForm
    /// Whether the text about a new password that is wrong is in sight.
    @State private var showsProblem = false
    @State private var submission = Submission()
    private let service: any PersonService
    private let onChanged: () -> Void

    init(_ service: any PersonService, profile: AccountProfile, onChanged: @escaping () -> Void) {
        self.service = service
        self.onChanged = onChanged
        _form = State(initialValue: PasswordForm(hasOld: profile.hasPassword))
    }

    var body: some View {
        SheetPage(
            title: .Account.changePassword, isBusy: submission.isBusy, isEdited: form.isEdited, error: error,
            focus: focus
        ) {
            Section { NoticeRow(.Account.changePasswordHint) }
            Section {
                if form.hasOld { old }
                new
            }
            if let failure = submission.failure, refused == nil { Section { ErrorRow(failure.text) } }
        } action: {
            MainButton(.Account.changePassword, isBusy: submission.isBusy, action: change)
                .disabled(!form.isComplete && !submission.isBusy)
        }
        .onAppear { focus = form.hasOld ? .old : .new }
        .onChange(of: focus) { if focus != .new { showsProblem = form.problem != nil } }
        .onChange(of: refused) { if let refused { focus = refused } }
        .task(id: form) { await typed() }
    }

    @ViewBuilder private var old: some View {
        PasswordRow(
            $form.old, name: .Account.currentPassword, identifier: "current-password", focus: $focus, .old, next: .new
        )
        .textContentType(.password)
        if let oldError { ErrorRow(oldError) }
    }

    @ViewBuilder private var new: some View {
        PasswordRow(
            $form.new, name: .Account.newPassword, identifier: "new-password",
            hint: newError == nil ? .Common.passwordRules : nil, focus: $focus, .new
        )
        .textContentType(.newPassword)
        .submitLabel(.go)
        .onSubmit(change)
        if let newError { ErrorRow(newError) }
    }

    /// The field that the server has refused.
    private var refused: Field? { PasswordForm.field(of: submission.failure) }
    private var oldError: LocalizedStringResource? { refused == .old ? submission.failure?.text : nil }

    private var newError: LocalizedStringResource? {
        if showsProblem, let problem = form.problem { return problem.text }
        return refused == .new ? submission.failure?.text : nil
    }

    private var error: LocalizedStringResource? {
        (focus == .new ? newError ?? oldError : oldError ?? newError) ?? submission.failure?.text
    }

    /// A corrected text loses its problem at once. A new problem waits for a pause, and a password that is still too
    /// short is none while the person types: the hint says how long it has to be.
    private func typed() async {
        submission.reset()
        if form.problem == nil { showsProblem = false }
        guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
        showsProblem = form.problem != nil && !(focus == .new && form.problem == .passwordShort)
    }

    private func change() {
        showsProblem = form.problem != nil
        guard form.isComplete else { return }
        let (old, new) = (form.hasOld ? Secret(form.old) : nil, Secret(form.new))
        submission.run { [service] in
            try await service.changePassword(from: old, to: new)
        } onSuccess: {
            dismiss()
            onChanged()
        }
    }
}
