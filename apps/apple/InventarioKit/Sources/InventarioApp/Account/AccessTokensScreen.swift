import InventarioCore
import SwiftUI

/// The tokens that let other programs work with the inventories of the person.
struct AccessTokensScreen: View {
    @Environment(Home.self) private var home
    @State private var loader: PageLoader<[AccessToken]>
    @State private var submission = Submission()
    @State private var question: Question?
    @State private var isCreating = false
    private let workspace: Workspace
    private let service: any TokenService

    init(_ workspace: Workspace) {
        self.workspace = workspace
        let service: any TokenService = workspace.connection
        self.service = service
        _loader = State(initialValue: PageLoader { try await service.accessTokens() })
    }

    var body: some View {
        AccountPage(title: .Account.apiTokens, workspace: workspace, loader: loader) { tokens in
            if tokens.isEmpty {
                EmptyState(
                    Text(.Account.tokensEmpty), symbol: "ellipsis.curlybraces",
                    explanation: Text(.Account.tokensEmptyHint)
                )
                .listRowBackground(Color.clear)
            }
            ForEach(tokens) { token in
                TokenRow(token: token, inventory: inventoryName(of: token)) { question = delete(token) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(.Account.createToken, systemImage: "plus") { isCreating = true }
                    .accessibilityIdentifier("create-token")
            }
        }
        .disabled(submission.isBusy)
        .asks($question, with: submission)
        .sheet(isPresented: $isCreating) {
            TokenSheet(service, inventories: home.inventories.filter(\.canWrite)) { Task { await loader.load() } }
        }
    }

    private func inventoryName(of token: AccessToken) -> String? {
        token.inventory.flatMap { id in home.inventories.first { $0.id == id }?.name }
    }

    private func delete(_ token: AccessToken) -> Question {
        Question(
            title: .Account.revokeToken, text: String(localized: .Account.revokeTokenConfirmation(token.name)),
            button: .Account.revokeToken
        ) {
            try await service.deleteAccessToken(token.id)
            await loader.load()
        }
    }
}

private struct TokenRow: View {
    let token: AccessToken
    let inventory: String?
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: token.name)
                    Text(verbatim: .facts(scope, inventory)).font(.note).foregroundStyle(.brandMuted)
                    Text(verbatim: .facts(end, use))
                        .font(.note)
                        .foregroundStyle(token.hasExpired ? .brandDanger : .brandMuted)
                }
            } icon: {
                Image(systemName: "key").foregroundStyle(.tint)
            }
            .labelStyle(.row)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("token")
            Button(role: .destructive, action: delete) {
                Label { Text(.Account.revokeToken) } icon: { Image(systemName: "trash") }.labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text(verbatim: "\(String(localized: .Account.revokeToken)), \(token.name)"))
            .accessibilityIdentifier("delete-token")
        }
    }

    private var scope: String? { token.scope.map { String(localized: $0.title) } }

    /// The server gives the moment at which the token stops working, which is the start of the next day for a token of
    /// this app. A second before is the last day.
    private var end: String? {
        if token.hasExpired { return String(localized: .Account.tokenExpired) }
        let day = token.expires?.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
        return day.map { String(localized: .Account.tokenUntil($0)) }
    }

    private var use: String {
        String(localized: token.lastUse.map { .Account.tokenUsed($0.moment) } ?? .Account.tokenUnused)
    }
}
