import InventarioCore
import SwiftUI

struct ConnectedAccountsScreen: View {
    @Environment(Banners.self) private var banners: Banners?
    @State private var accounts: PageLoader<ConnectedAccounts>
    @State private var attempt = AccountLink()
    @State private var submission = Submission()
    @State private var question: Question?
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
        _accounts = State(initialValue: PageLoader { try await workspace.connection.connectedAccounts() })
    }

    private var busy: Bool { submission.isBusy || attempt.step != nil }

    var body: some View {
        AccountPage(title: .Account.connectedAccounts, workspace: workspace, loader: accounts) { list in
            Section {
                NoticeRow(.Connected.connectedHint)
                if !list.canLink && !list.available.isEmpty { Text(.Connected.connectedBySignIn) }
                if let failure = attempt.failure { ErrorRow(failure.text) }
                if list.isEmpty { Text(.Connected.connectedNone) }
                progress
            }
            Section {
                ForEach(list.linked) { identity in
                    let email = Text(verbatim: identity.email)
                        .accessibilityLabel(Text(.Common.email))
                        .accessibilityValue(Text(verbatim: identity.email))
                        .accessibilityIdentifier("linked-email-\(identity.id)")
                    row(identity.provider, detail: email) {
                        Button(.Connected.disconnect, role: .destructive) {
                            question = disconnect(identity.provider)
                        }
                        .accessibilityLabel(actionLabel(.Connected.disconnect, identity.provider))
                        .accessibilityIdentifier("disconnect-\(identity.id)")
                    }
                }
                ForEach(list.available) { provider in
                    row(provider, detail: Text(.Connected.connectedNot)) {
                        if list.canLink {
                            Button(.Connected.connectProvider) { connect(provider) }
                                .accessibilityLabel(actionLabel(.Connected.connectProvider, provider))
                                .accessibilityIdentifier("connect-\(provider.id)")
                        }
                    }
                }
            }
            .disabled(busy)
        }
        .asks($question, with: submission)
        .navigationBarBackButtonHidden(attempt.step == .finishing)
        .interactiveDismissDisabled(busy)
        .onDisappear { attempt.leave() }
    }

    @ViewBuilder private var progress: some View {
        switch attempt.step {
        case .browsing: ProviderProgress(step: .inBrowser, cancel: attempt.cancel)
        case .finishing:
            HStack {
                ProgressView()
                Text(.Connected.connectedFinishing)
            }
            .accessibilityElement(children: .combine)
            .onAppear(perform: LocalizedStringResource.Connected.connectedFinishing.announce)
        case nil: EmptyView()
        }
    }

    private func row<Detail: View, Action: View>(
        _ provider: SignInProvider, detail: Detail, @ViewBuilder action: () -> Action
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: provider.label).font(.headline)
            detail.foregroundStyle(.brandMuted)
            if !workspace.active.isBorrowed {
                action().buttonStyle(.borderless)
            }
        }
    }

    // VoiceOver can list buttons without their rows, and people can turn off hints.
    private func actionLabel(_ action: LocalizedStringResource, _ provider: SignInProvider) -> Text {
        Text(verbatim: "\(String(localized: action)), \(provider.label)")
    }

    private func connect(_ provider: SignInProvider) {
        guard !busy, !workspace.active.isBorrowed else { return }
        attempt.start(provider) { provider, finishing in
            try await workspace.connection.connect(provider, in: ProviderSheet(), finishing: finishing)
        } done: { failure in
            if failure == nil { banners?.show(.Connected.connectedDone(provider.label)) }
            if failure == nil || failure == .ssoSecondAccount {
                accounts.invalidate()
                await accounts.load(in: workspace)
            }
        }
    }

    private func disconnect(_ provider: SignInProvider) -> Question {
        Question(
            title: .Connected.disconnect, text: String(localized: .Connected.disconnectConfirmation(provider.label)),
            button: .Connected.disconnect
        ) {
            guard !workspace.active.isBorrowed else { throw Failure.forbidden }
            try await workspace.connection.disconnect(provider)
            attempt.leave()
            accounts.invalidate()
            await accounts.load(in: workspace)
        }
    }
}
