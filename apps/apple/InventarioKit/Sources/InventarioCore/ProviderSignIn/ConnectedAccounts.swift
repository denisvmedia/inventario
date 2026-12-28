import Foundation

/// A provider may stop accepting new connections while people still have linked identities.
public struct ConnectedAccounts: Sendable, Equatable, Confidential {
    public struct Identity: Identifiable, Equatable, Sendable, Confidential {
        public let provider: SignInProvider
        public let email: String

        public var id: String { provider.id }
    }

    public let linked: [Identity]
    public let available: [SignInProvider]
    public let canLink: Bool

    public var isEmpty: Bool { linked.isEmpty && available.isEmpty }

    init(offer: JSONValue, identities: JSONValue) {
        let providers = SignInProvider.offered(in: offer)
        let labels = Dictionary(uniqueKeysWithValues: providers.map { ($0.id, $0.label) })
        let defaults = ["google": "Google", "github": "GitHub"]
        var seen = Set<String>()
        linked = identities[Field.identities].list.compactMap { row in
            let name = row[Field.provider].text
            guard let provider = SignInProvider(name: name, label: labels[name] ?? defaults[name] ?? name),
                  seen.insert(name).inserted else { return nil }
            return Identity(provider: provider, email: row[Field.email].text)
        }
        available = providers.filter { !seen.contains($0.id) }
        canLink = offer[Field.canLink].flag == true
    }
}

extension ConnectedAccounts: WireModel {
    enum Field: String {
        case identities, provider, email
        case canLink = "can_link"
    }

    static let schemas = [
        WireSchema("apiserver.linkedIdentitiesResponse", [Field.identities]),
        WireSchema("apiserver.linkedIdentityEntry", [Field.provider, .email]),
        WireSchema("apiserver.mobileProviderListResponse", [Field.canLink])
    ]
}

extension Connection {
    public func connectedAccounts() async throws -> ConnectedAccounts {
        let start = try current()
        let offer: JSONValue
        do {
            offer = try await ask(ProviderSession.providers)
        } catch Failure.missing {
            offer = .null
        }
        try latest(of: start)
        let identities: JSONValue
        do {
            identities = try await api(ProviderSession.identities)
        } catch Failure.missing {
            // An older server may provide sign-in only.
            identities = .null
        }
        try latest(of: start)
        return ConnectedAccounts(offer: offer, identities: identities)
    }

    /// Keep the browser visit and redemption on the sign-in that opened this page. The caller can still
    /// cancel at the handoff, before the one-use grant goes to the server.
    public func connect(
        _ provider: SignInProvider, in web: any WebSession,
        finishing: @MainActor @Sendable () throws -> Void
    ) async throws {
        let start = try current()
        let grant = try await authorize(with: provider, for: .link, in: web)
        try Task.checkCancellation()
        try await finishing()
        try Task.checkCancellation()
        let operation = ProviderSession.link
        let call = Call(
            method: operation.method, url: try endpoint.api(operation),
            body: .json(["grant": .text(grant.value.value), "code_verifier": .text(grant.verifier.value)])
        )
        do {
            try await authorized(as: start) { session in
                _ = try await self.json(call, as: session)
            }
        } catch Failure.invalidFields {
            throw Failure.ssoExpired
        } catch Failure.conflict {
            throw Failure.ssoTaken
        } catch Failure.credentials {
            throw Failure.expired
        }
        try latest(of: start)
    }

    public func disconnect(_ provider: SignInProvider) async throws {
        do {
            _ = try await api(ProviderSession.disconnect, provider.id)
        } catch Failure.conflict {
            throw Failure.lastSignIn
        }
    }
}
