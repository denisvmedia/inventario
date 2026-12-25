import InventarioCore
import SwiftUI

/// Asks before the account is deleted for good.
struct DeleteAccountSheet: View {
    private enum Field {
        case password
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(Exit.self) private var exit
    @Environment(Uploads.self) private var uploads
    @FocusState private var focus: Field?
    @State private var password = ""
    @State private var submission = Submission()
    /// Only a new answer of the server says whether the account has a password.
    @State private var loader: PageLoader<AccountProfile>
    private let service: any PersonService

    init(_ service: any PersonService) {
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.profile() })
    }

    var body: some View {
        SheetPage(
            title: .Settings.deleteAccount, isBusy: submission.isBusy, isEdited: !password.isEmpty, error: error,
            focus: focus
        ) {
            Section {
                NoticeRow(
                    .Settings.deleteIntro, detail: uploads.unsent > 0 ? .Shell.unsentFilesDeleted(uploads.unsent) : nil
                )
            }
            Section {
                if let profile = loader.value {
                    if profile.hasPassword {
                        PasswordRow($password, focus: $focus, .password)
                            .textContentType(.password)
                            .submitLabel(.done)
                    }
                    if let error { ErrorRow(error) }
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
    }

    /// The server gives one status for a wrong password and for an account that still owns something, so the text names
    /// both. Without the network, nothing was refused.
    private var error: LocalizedStringResource? {
        guard let failure = submission.failure else { return nil }
        return failure == .network || failure == .rateLimited ? failure.text : .Settings.deletionError
    }

    private var canDelete: Bool { loader.value.map { !$0.hasPassword || !password.isEmpty } ?? false }

    private func load() async {
        await loader.load()
        if loader.value?.hasPassword == true { focus = .password }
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
