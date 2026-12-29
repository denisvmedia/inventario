import CoreTransferable
import InventarioCore
import PhotosUI
import SwiftUI

/// The person with their photo, and the ways to everything about the account.
struct AccountScreen: View {
    private enum Sheet: Identifiable {
        case profile(AccountProfile), password(AccountProfile)

        var id: String {
            switch self {
            case .profile: "profile"
            case .password: "password"
            }
        }
    }

    @Environment(\.open) private var open
    @Environment(\.horizontalSizeClass) private var width
    @Environment(Home.self) private var home
    @Environment(Person.self) private var person
    @Environment(Banners.self) private var banners: Banners?
    @State private var sheet: Sheet?
    @State private var accounts: PageLoader<ConnectedAccounts>
    @State private var twoStep: PageLoader<TwoStepStatus>
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any TwoStepService = workspace.connection
        _accounts = State(initialValue: PageLoader { try await workspace.connection.connectedAccounts() })
        _twoStep = State(initialValue: PageLoader { try await service.twoStepStatus() })
    }

    var body: some View {
        List {
            PhotoHeader(account: home.account, person: person)
            Group {
                if let failure = person.failure { FailureRow(failure) { Task { await load() } } }
                Section {
                    PageRow(.Account.editProfile, hint: .Account.editProfileHint, symbol: "pencil", hasPage: false) {
                        sheet = person.profile.map(Sheet.profile)
                    }
                    .accessibilityIdentifier("edit-profile")
                    // Changing credentials ends every session and requires the user's own sign-in.
                    if !workspace.active.isBorrowed {
                        PageRow(.Account.changePassword, symbol: "key", hasPage: false) {
                            sheet = person.profile.map(Sheet.password)
                        }
                        .accessibilityIdentifier("change-password")
                    }
                }
                .disabled(person.profile == nil)
                security
                // The server keeps both from an operator who uses the account of somebody else.
                if !workspace.active.isBorrowed { data }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(.Account.account)
        // Let the last hint scroll clear of the fade above the bottom tabs.
        .contentMargins(.bottom, width == .compact ? BarSize.button : nil, for: .scrollContent)
        .refreshable { await load() }
        // Also when the person comes back, because the page of the second step can have changed it.
        .task(id: workspace.version) { await load() }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .profile(let profile):
                ProfileSheet(person, profile: profile, inventories: home.inventories) {
                    banners?.show(.Account.changesSaved)
                }
            case .password(let profile):
                PasswordSheet(workspace.connection, profile: profile, twoStep: twoStep.value) {
                    banners?.show(.Account.passwordChanged)
                }
            }
        }
    }

    private var security: some View {
        Section {
            PageRow(.Account.twoStep, detail: twoStep.value.map { Text($0.title) }, symbol: "lock.shield") {
                open(.twoStep)
            }
            .disabled(workspace.active.isBorrowed)
            .accessibilityIdentifier("two-step")
            if let list = accounts.value, !list.isEmpty {
                let names = list.linked.map { $0.provider.label }.formatted(.list(type: .and))
                PageRow(
                    .Account.connectedAccounts,
                    detail: names.isEmpty ? Text(.Connected.connectedNone) : Text(verbatim: names), symbol: "link"
                ) { open(.connectedAccounts) }
                .accessibilityIdentifier("connected-accounts")
            }
            PageRow(.Account.sessions, hint: .Account.sessionsHint, symbol: "ipad.and.iphone") { open(.devices) }
                .accessibilityIdentifier("devices")
            PageRow(.Account.loginHistory, hint: .Account.loginHistoryHint, symbol: "clock.arrow.circlepath") {
                open(.signInHistory)
            }
            .accessibilityIdentifier("sign-in-history")
        }
    }

    private var data: some View {
        Section {
            PageRow(.Account.apiTokens, hint: .Account.apiTokensHint, symbol: "ellipsis.curlybraces") {
                open(.accessTokens)
            }
            .accessibilityIdentifier("access-tokens")
            PageRow(.Account.personalExport, hint: .Account.personalExportHint, symbol: "archivebox") {
                open(.personalExport)
            }
            .accessibilityIdentifier("personal-export")
        }
    }

    private func load() async {
        async let providers: Void = accounts.load(in: workspace)
        async let status: Void = twoStep.load(in: workspace)
        await person.load()
        await status
        await providers
        if let failure = person.failure { workspace.missed(failure) }
    }
}

extension PageLoader {
    /// Each request can lose the connection independently while the other account rows still load.
    func load(in workspace: Workspace) async {
        await load()
        if let failure { workspace.missed(failure) }
    }
}

extension TwoStepStatus {
    var title: LocalizedStringResource {
        switch self {
        case .off: .Account.twoStepOff
        case .active(let codes): .Account.twoStepOn(codes)
        }
    }
}

/// The photo, the name and the email. A tap on the photo changes it.
private struct PhotoHeader: View {
    @State private var submission = Submission()
    @State private var isPicking = false
    @State private var picked: PhotosPickerItem?
    let account: Account
    let person: Person

    var body: some View {
        VStack(spacing: 8) {
            if person.photo == nil {
                Button { isPicking = true } label: { photo }.buttonStyle(.plain)
            } else {
                Menu {
                    Button(.Account.choosePhoto, systemImage: "photo") { isPicking = true }
                        .accessibilityIdentifier("choose-photo")
                    Button(.Account.removePhoto, systemImage: "trash", role: .destructive) {
                        submission.run(person.removePhoto) { _ in }
                    }
                    .accessibilityIdentifier("remove-photo")
                } label: {
                    photo
                }
                .buttonStyle(.plain)
            }
            Text(verbatim: account.displayName)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("account-name")
            if account.displayName != account.email {
                Text(verbatim: account.email)
                    .foregroundStyle(.brandMuted)
                    .multilineTextAlignment(.center)
                    .accessibilityLabel(Text(.Common.email))
                    .accessibilityValue(Text(verbatim: account.email))
                    .accessibilityIdentifier("account-email")
            }
            if let failure = submission.failure { ErrorText(failure.text) }
        }
        .frame(maxWidth: .infinity)
        .disabled(submission.isBusy)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .photosPicker(isPresented: $isPicking, selection: $picked, matching: .images)
        .onChange(of: picked) {
            guard let picked else { return }
            self.picked = nil
            submission.run { try await use(picked) } onSuccess: { _ in }
        }
    }

    private var photo: some View {
        InitialsBadge(account: account, size: 96)
            .overlay { if submission.isBusy { ProgressView().controlSize(.large).tint(.brandOnAccent) } }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.tint)
                    .frame(width: 32, height: 32)
                    .background(.brandSurface, in: .circle)
            }
            .contentShape(.circle)
            .accessibilityElement()
            .accessibilityLabel(Text(.Account.profilePhoto))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("photo")
    }

    private func use(_ item: PhotosPickerItem) async throws {
        guard let picture = try? await item.loadTransferable(type: PickedPicture.self) else {
            throw Failure.photoMissing
        }
        defer { try? FileManager.default.removeItem(at: picture.file) }
        try await person.setPhoto(picture.file)
    }
}

/// A picture of the photo library as a file, which can be larger than the memory for it.
nonisolated private struct PickedPicture: Transferable {
    let file: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let copy = TemporaryFile.picked.url()
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedPicture(file: copy)
        }
    }
}
