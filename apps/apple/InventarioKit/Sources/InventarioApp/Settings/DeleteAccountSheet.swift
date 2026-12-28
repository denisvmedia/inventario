import InventarioCore
import SwiftUI

/// Asks before the account is deleted for good.
struct DeleteAccountSheet: View {
    private enum Field {
        case password
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(Exit.self) private var exit
    @Environment(Uploads.self) private var uploads
    @FocusState private var focus: Field?
    @State private var password = ""
    @State private var submission = Submission()
    /// Only a new answer of the server says whether the account has a password.
    @State private var loader: PageLoader<AccountProfile>
    private let service: any PersonService
    private let openCopies: () -> Void

    /// `openCopies` leads to the page with the copies of the personal data, after the sheet is closed.
    init(_ service: any PersonService, openCopies: @escaping () -> Void) {
        self.service = service
        self.openCopies = openCopies
        _loader = State(initialValue: PageLoader { try await service.profile() })
    }

    var body: some View {
        SheetPage(
            title: .Settings.deleteAccount, isBusy: submission.isBusy, isEdited: !password.isEmpty,
            error: submission.failure?.text, focus: focus
        ) {
            Section {
                NoticeRow(
                    .Settings.deleteIntro, detail: uploads.unsent > 0 ? .Shell.unsentFilesDeleted(uploads.unsent) : nil
                )
            }
            Section {
                PageRow(.Account.personalExport, hint: .Settings.deleteCopyHint, symbol: "archivebox") {
                    dismiss()
                    openCopies()
                }
                .disabled(submission.isBusy)
                .accessibilityIdentifier("copy-first")
            }
            .listRowBackground(Color.brandSurface)
            Section {
                if let profile = loader.value {
                    if profile.hasPassword {
                        PasswordRow($password, focus: $focus, .password)
                            .textContentType(.password)
                            .submitLabel(.done)
                    } else {
                        Text(.Settings.deleteNoPassword).foregroundStyle(.brandMuted)
                    }
                    if let failure = submission.failure { ErrorRow(failure.text) }
                } else if let failure = loader.failure {
                    FailureRow(failure) { Task { await load() } }.listRowBackground(Color.brandSurface)
                } else {
                    ProgressLine().listRowBackground(Color.clear)
                }
            }
        } action: {
            MainButton(.Settings.deleteConfirm, isBusy: submission.isBusy, action: delete)
                .tint(.brandDanger)
                .disabled(!canDelete && !submission.isBusy)
        }
        .task(load)
        .onChange(of: password, submission.reset)
        .onChange(of: submission.failure) {
            guard submission.failure != nil, let profile = loader.value else { return }
            if !profile.hasPassword {
                // The account can have got a password on another device since the sheet was opened.
                Task { await load() }
            } else if submission.failure == .wrongPassword {
                focus = .password
            }
        }
    }

    private var canDelete: Bool { loader.value.map { !$0.hasPassword || !password.isEmpty } ?? false }

    private func load() async {
        await loader.load()
        // With text this large the field is far below, and the keyboard would hide what the deletion does.
        if loader.value?.hasPassword == true, !typeSize.isAccessibilitySize { focus = .password }
    }

    private func delete() {
        guard let profile = loader.value, canDelete else { return }
        let password = profile.hasPassword ? Secret(password) : nil
        submission.run { [service] in
            try await service.deleteAccount(password: password)
            // The session is over on the server. This device forgets it, and the sign-in takes the place of this page.
            await exit.leave()
        } onSuccess: {
            dismiss()
        }
    }
}
