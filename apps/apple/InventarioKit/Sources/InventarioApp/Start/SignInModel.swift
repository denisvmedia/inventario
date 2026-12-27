import InventarioCore
import Observation

/// The requests of a sign-in.
public protocol SignInService: Sendable {
    func login(email: String, password: Secret) async throws -> SignInResult
    func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult
    func authorize(
        with provider: SignInProvider, for purpose: ProviderPurpose, in web: any WebSession
    ) async throws -> ProviderGrant
    func signIn(with grant: ProviderGrant) async throws -> SignInResult
}

extension Connection: SignInService {}

/// A sign-in with a password or a provider and, when the account has one, a second step.
///
/// Nothing tells its owner about the new session: the connection does, through `Connections.updates`.
@Observable
public final class SignInModel {
    enum Way {
        case password, provider
    }

    /// How far a sign-in with a provider is.
    enum ProviderStep {
        /// The person is on the pages of the provider.
        case inBrowser
        /// The server is about to answer. There is no way back from here, because it takes a grant only once.
        case finishing
    }

    /// The code of an authenticator app is complete with this number of digits.
    static let codeLength = 6

    /// The email stays the same during a request, because the answer is about the one that was sent.
    public var email: String {
        get { address }
        set {
            guard !isBusy, newValue != address else { return }
            address = newValue
            failure = nil
        }
    }
    /// What is typed during a request would be lost with its answer.
    public var password: String {
        get { secret }
        set { if !isBusy { secret = newValue } }
    }
    /// The code of the second step. One from an authenticator app is sent with its last digit.
    public var code: String {
        get { entry }
        set {
            let old = entry
            if !isBusy { entry = isBackup ? newValue : Self.digits(of: newValue) }
            guard entry != old, !entry.isEmpty else { return }
            failure = nil
            if !isBackup, entry.count == Self.codeLength { verify() }
        }
    }
    /// Whether `code` is one of the backup codes of the account.
    public var isBackup = false {
        didSet {
            entry = ""
            failure = nil
        }
    }
    public private(set) var failure: Failure?
    public private(set) var isBusy = false
    /// The way that the person has taken last. A failure belongs to it.
    private(set) var way = Way.password
    /// Nil when no sign-in with a provider is under way.
    private(set) var providerStep: ProviderStep?
    /// Stands for the password in the second step. Nil in the first one.
    private var token: Secret?
    private var address = ""
    private var secret = ""
    private var entry = ""
    private(set) var work: Task<Void, Never>?

    private let service: any SignInService

    /// `token` begins with the second step. The server gives it when the app has signed in by itself after a new
    /// password.
    public init(_ service: any SignInService, token: Secret? = nil) {
        self.service = service
        self.token = token
    }

    /// The screen that owns the model is gone for good, and nobody can use what a provider answers.
    isolated deinit {
        cancelProvider()
    }

    public var needsCode: Bool { token != nil }
    public var canSignIn: Bool { !isBusy && !email.isBlank && !password.isEmpty }
    public var canVerify: Bool { !isBusy && !code.isBlank }

    public func signIn() {
        guard canSignIn else { return }
        let (email, password) = (email.trimmingCharacters(in: .whitespacesAndNewlines), password)
        way = .password
        run { try await $0.login(email: email, password: Secret(password)) }
    }

    /// Sends the person to a provider, and signs in with what they come back with. An attempt that is under way goes on
    /// instead.
    func signIn(with provider: SignInProvider, in web: any WebSession) {
        guard !isBusy else { return }
        password = ""
        (way, providerStep) = (.provider, .inBrowser)
        run { [weak self] service in
            let grant = try await service.authorize(with: provider, for: .signIn, in: web)
            try Task.checkCancellation()
            self?.providerStep = .finishing
            return try await service.signIn(with: grant)
        }
    }

    /// Closes the pages of the provider.
    func cancelProvider() {
        if providerStep == .inBrowser { work?.cancel() }
    }

    public func verify() {
        guard let token, canVerify else { return }
        let (code, isBackup) = (code, isBackup)
        run { try await $0.verify(token, code: Secret(code), isBackup: isBackup) }
    }

    /// Goes back to the email and the password.
    public func cancelSecondStep() {
        guard !isBusy else { return }
        token = nil
        isBackup = false
    }

    /// The digits of a code, also of one that was pasted with a space in it.
    static func digits(of text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(codeLength))
    }

    private func run(_ step: @escaping (any SignInService) async throws -> SignInResult) {
        failure = nil
        isBusy = true
        // The model lives as long as its screen, and not as long as the request.
        work = Task { [weak self, service] in
            let result: Result<SignInResult, any Error>
            do { result = .success(try await step(service)) } catch { result = .failure(error) }
            self?.finish(result)
        }
    }

    private func finish(_ result: Result<SignInResult, any Error>) {
        switch result {
        case .success(.needsCode(let token)): self.token = token
        // The person has kept the files of another account. The code of the second step is used up.
        case .success(.declined): token = nil
        case .success(.signedIn): break
        // The person has ended it, or it was about another server.
        case .failure(is CancellationError): break
        case .failure(let error): failure = error as? Failure ?? .unexpected
        }
        (isBusy, providerStep) = (false, nil)
        (secret, entry) = ("", "")
    }
}
