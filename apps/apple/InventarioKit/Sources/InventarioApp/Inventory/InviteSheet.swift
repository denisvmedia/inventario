import InventarioCore
import SwiftUI

/// What is in the form for an invitation.
struct InviteForm: Equatable, Confidential {
    var role: Role? = .user
    /// Blank for a link that the person shares.
    var email = "" {
        didSet { email = email.cut(to: SentInvitation.longestEmail) }
    }

    var isEdited: Bool { self != InviteForm() }
    var isByEmail: Bool { !email.isBlank }
    var isEmailWrong: Bool { isByEmail && !email.isEmailAddress }
}

/// Invites somebody. The server sends the invitation to an email address, or the person shares the link.
struct InviteSheet: View {
    private enum Field {
        case email
    }

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var form = InviteForm()
    /// Whether the text about a wrong address is in sight.
    @State private var showsProblem = false
    @State private var submission = Submission()
    /// The invitation whose link the system offers to share.
    @State private var shared: SentInvitation?
    private let service: any MemberService
    private let inventory: Inventory
    private let endpoint: Endpoint
    private let onChange: (LocalizedStringResource?) -> Void

    init(
        _ service: any MemberService, inventory: Inventory, endpoint: Endpoint,
        onChange: @escaping (LocalizedStringResource?) -> Void
    ) {
        self.service = service
        self.inventory = inventory
        self.endpoint = endpoint
        self.onChange = onChange
    }

    var body: some View {
        SheetPage(
            title: .Inventory.createInvite, isBusy: submission.isBusy || shared != nil, isEdited: form.isEdited,
            error: error, focus: focus
        ) {
            Section {
                // The person can read how long the link works while they choose where to send it.
                NoticeRow(.Inventory.inviteOnce, detail: shared.map { "\($0.details)" })
            }
            RolePicker(roles: Role.invites, role: $form.role)
            Section {
                FieldRow(
                    .Inventory.inviteEmail, text: $form.email, hint: .Inventory.inviteEmailHint, focus: $focus, .email
                )
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityIdentifier("invite-email")
                if let error { ErrorRow(error) }
            }
        } action: {
            // The button says what happens: the server sends an email, or iOS offers to share the link.
            MainButton(
                form.isByEmail ? .Common.send : .Inventory.shareLink, isBusy: submission.isBusy, action: invite
            )
            .disabled(shared != nil)
        }
        .background { ShareSheet(link: shared.flatMap(link), onClose: close) }
        .onChange(of: form) {
            submission.reset()
            showsProblem = false
        }
    }

    private var error: LocalizedStringResource? {
        showsProblem && form.isEmailWrong ? .Common.emailError : submission.failure?.text
    }

    /// Nil for an invitation that the server has sent.
    private func link(of invitation: SentInvitation) -> URL? {
        invitation.email == nil ? try? endpoint.site(["invite", invitation.token]) : nil
    }

    private func invite() {
        guard let role = form.role else { return }
        guard !form.isEmailWrong else {
            showsProblem = true
            focus = .email
            return
        }
        focus = nil
        submission.run { [service, inventory, form] in
            try await service.invite(as: role, email: form.isByEmail ? form.email : nil, to: inventory)
        } onSuccess: { invitation in
            if link(of: invitation) == nil { close() } else { shared = invitation }
        }
    }

    /// The invitation is in the list from now on, also when the person has not shared its link.
    private func close() {
        dismiss()
        onChange(.Inventory.inviteCreated)
    }
}

/// Opens the sheet of the system that shares a link as soon as there is one. A `ShareLink` would need one more tap. On
/// an iPad, the sheet is a popover at the button.
private struct ShareSheet: UIViewControllerRepresentable {
    let link: URL?
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ anchor: UIViewController, context: Context) {
        guard let link, anchor.presentedViewController == nil else { return }
        let sheet = UIActivityViewController(activityItems: [link], applicationActivities: nil)
        sheet.completionWithItemsHandler = { [weak anchor] activity, isDone, _, _ in
            if activity == nil || isDone { return onClose() }
            // Somebody who leaves one app without sending the link can choose another one, and the sheet stays for it.
            Task {
                try? await Task.sleep(for: .seconds(1))
                if anchor?.presentedViewController == nil { onClose() }
            }
        }
        // The window has to know the anchor first.
        Task {
            guard anchor.presentedViewController == nil else { return }
            let view = anchor.view
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = view.map {
                CGRect(x: $0.bounds.midX, y: $0.bounds.maxY - 80, width: 1, height: 1)
            } ?? .zero
            anchor.present(sheet, animated: true)
        }
    }
}
