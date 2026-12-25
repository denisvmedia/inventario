/// What a person enters to get an account on a server.
public struct NewAccount: Sendable, Confidential {
    let name: String
    let email: String
    let password: Secret
    let invitation: String?

    /// `invitation` is the token, as `Endpoint.invitation` gives it.
    public init(name: String, email: String, password: Secret, invitation: String? = nil) {
        self.name = name
        self.email = email
        self.password = password
        self.invitation = invitation
    }

    /// What a new account waits for.
    public enum Status: Sendable, Equatable, CaseIterable {
        /// Nothing: the person can sign in.
        case active
        /// An administrator has to approve it.
        case needsApproval
        /// The person has to open the link in an email.
        case needsEmail
    }
}

extension NewAccount.Status: WireModel {
    enum Field: String {
        case status
    }

    static let schemas = [WireSchema("apiserver.RegisterResponse", [Field.status])]

    init(_ answer: JSONValue) {
        self = switch answer[Field.status].text {
        case "active": .active
        case "approval_required": .needsApproval
        default: .needsEmail
        }
    }
}

extension Connection {
    /// Creates an account. It does not sign in, and the server does not say whether the address had an account before.
    public func register(_ account: NewAccount) async throws -> NewAccount.Status {
        var body: JSONObject = [
            "name": .text(account.name.trimmed), "email": .text(account.email.trimmed),
            "password": .text(account.password.value)
        ]
        body["invite_token"] = account.invitation.map(JSONValue.text)
        do {
            return NewAccount.Status(try await ask(Registration.register, body: .object(body)))
        } catch Failure.forbidden {
            throw Failure.registrationClosed
        }
    }

    /// Asks for an email with a link to set a new password. The server gives the same answer to every address.
    public func requestPasswordReset(for email: String) async throws {
        _ = try await ask(Registration.forgotPassword, body: ["email": .text(email.trimmed)])
    }
}
