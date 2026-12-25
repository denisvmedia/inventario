import InventarioCore
import Observation

/// The requests of a sign-in.
public protocol SignInService: Sendable {
    func login(email: String, password: Secret) async throws -> SignInResult
    func verify(_ token: Secret, code: Secret, isBackup: Bool) async throws -> SignInResult
}

extension Connection: SignInService {}

/// A sign-in with a password and, when the account has one, a second step.
///
/// Nothing tells its owner about the new session: the connection does, through `Connections.updates`.
@Observable
public final class SignInModel {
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
    /// Stands for the password in the second step. Nil in the first one.
    private var token: Secret?
    private var address = ""
    private var secret = ""
    private var entry = ""
    private(set) var work: Task<Void, Never>?

    private let service: any SignInService

    public init(_ service: any SignInService) {
        self.service = service
    }

    public var needsCode: Bool { token != nil }
    public var canSignIn: Bool { !isBusy && !email.isBlank && !password.isEmpty }
    public var canVerify: Bool { !isBusy && !code.isBlank }

    public func signIn() {
        guard canSignIn else { return }
        let (email, password) = (email.trimmingCharacters(in: .whitespacesAndNewlines), password)
        run { try await $0.login(email: email, password: Secret(password)) }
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

    private static func digits(of text: String) -> String {
        String(text.filter { $0.isASCII && $0.isNumber }.prefix(codeLength))
    }

    private func run(_ step: @escaping (any SignInService) async throws -> SignInResult) {
        failure = nil
        isBusy = true
        work = Task {
            var next = token
            do {
                if case .needsCode(let token) = try await step(service) { next = token }
            } catch {
                failure = error as? Failure ?? .unexpected
            }
            isBusy = false
            (secret, entry, token) = ("", "", next)
        }
    }
}
