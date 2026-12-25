import Foundation

/// Shows pages of the web to a person.
public protocol WebSession: Sendable {
    /// Opens `address` and returns the first address with `scheme` that a page leads to. `Failure.ssoCanceled` means
    /// that the person has closed the page. When the task is canceled, the page closes.
    func open(_ address: URL, until scheme: String) async throws -> URL
}

/// Proves that the person was at the provider. It is good for one use and about a minute.
public struct ProviderGrant: Sendable, Hashable, Confidential {
    let value: Secret
    let verifier: Secret

    public init(_ value: Secret, verifier: Secret) {
        self.value = value
        self.verifier = verifier
    }
}

extension Connection {
    /// The providers that the server offers for signing in. A server from before they existed has none.
    public func signInProviders() async throws -> [SignInProvider] {
        do {
            return SignInProvider.offered(in: try await ask(ProviderSession.providers))
        } catch Failure.missing {
            return []
        }
    }

    /// Sends the person to a provider and returns what they come back with.
    ///
    /// A visit belongs to this connection and to the account that was open at its start. When one of them has gone
    /// meanwhile, the visit ends with a `CancellationError`, whatever came of it.
    public func authorize(
        with provider: SignInProvider, for purpose: ProviderPurpose, in web: any WebSession
    ) async throws -> ProviderGrant {
        let signIn = try presentSignIn()
        let attempt = try ProviderAttempt()
        let page = try attempt.page(of: provider, for: purpose, on: endpoint)
        let visit: Result<URL, any Error>
        do {
            visit = .success(try await web.open(page, until: ProviderReturn.scheme))
        } catch {
            visit = .failure(error)
        }
        guard try presentSignIn() == signIn else { throw CancellationError() }
        // The page is gone, so there is nothing to wait for after an address that means something else.
        switch ProviderReturn(try visit.get().absoluteString, state: attempt.state, server: endpoint) {
        case .grant(let grant): return ProviderGrant(grant, verifier: attempt.verifier)
        case .failure(let failure): throw failure
        case nil: throw Failure.ssoExpired
        }
    }

    /// Signs in after a visit with the purpose `.signIn`.
    public func signIn(with grant: ProviderGrant) async throws -> SignInResult {
        do {
            return try await signIn(
                ProviderSession.exchange,
                ["grant": .text(grant.value.value), "code_verifier": .text(grant.verifier.value)]
            )
        } catch Failure.credentials {
            throw Failure.ssoExpired
        }
    }
}
