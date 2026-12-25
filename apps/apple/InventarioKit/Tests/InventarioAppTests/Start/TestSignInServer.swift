import Foundation
import InventarioCore
import Synchronization

@testable import InventarioApp

/// Gives its answers in their order, whatever it is asked.
nonisolated final class TestSignInServer: SignInService {
    enum Call: Equatable {
        case login(String, Secret)
        case verify(Secret, Secret, Bool)
        case exchange(ProviderGrant)
    }

    private let state: Mutex<(answers: [Result<SignInResult, Failure>], calls: [Call])>
    private let exchange: @Sendable () async throws -> Void

    /// `exchange` is what the server does with a grant before it answers.
    init(_ answers: [Result<SignInResult, Failure>], exchange: @escaping @Sendable () async throws -> Void = {}) {
        state = Mutex((answers, []))
        self.exchange = exchange
    }

    convenience init(_ answers: Result<SignInResult, Failure>...) {
        self.init(answers)
    }

    var calls: [Call] { state.withLock { $0.calls } }

    func login(email: String, password: Secret) async throws -> SignInResult {
        try answer(to: .login(email, password))
    }

    func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult {
        try answer(to: .verify(token, code, isBackup))
    }

    /// The core checks the address in tests of its own.
    func authorize(
        with provider: SignInProvider, for purpose: ProviderPurpose, in web: any WebSession
    ) async throws -> ProviderGrant {
        let address = try await web.open(URL(filePath: "/\(provider.id)/\(purpose)"), until: "test")
        return ProviderGrant(Secret(address.absoluteString), verifier: Secret("verifier"))
    }

    func signIn(with grant: ProviderGrant) async throws -> SignInResult {
        try await exchange()
        return try answer(to: .exchange(grant))
    }

    private func answer(to call: Call) throws -> SignInResult {
        try state.withLock { state in
            state.calls.append(call)
            return try state.answers.removeFirst().get()
        }
    }
}

extension SignInResult {
    static let sample = SignInResult.signedIn(Account(id: "1", name: "Person", email: "person@example.org"))
    static let sampleCode = SignInResult.needsCode(Secret("token"))
}
