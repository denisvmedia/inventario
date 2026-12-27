import Foundation

/// What an operator may do. The server decides that. The app only leaves out what it would refuse.
public enum OperatorRole: String, CaseIterable, Sendable {
    /// Does everything.
    case platformAdmin = "platform_admin"
    /// Looks and helps, but changes no tenant.
    case supportAgent = "support_agent"
}

/// What the server says about the operator who is signed in.
public struct OperatorProfile: Sendable, Equatable {
    /// Nil when the server names a role that this version does not know.
    public let role: OperatorRole?
    public let needsSecondStep: Bool
    public let lastSignIn: Date?

    public init(role: OperatorRole?, needsSecondStep: Bool, lastSignIn: Date?) {
        self.role = role
        self.needsSecondStep = needsSecondStep
        self.lastSignIn = lastSignIn
    }
}

extension OperatorProfile: WireModel {
    enum Field: String {
        case role
        case needsSecondStep = "mfa_enforced"
        case lastSignIn = "last_login_at"
    }

    static let schemas = [WireSchema("apiserver.BackofficeProfile", [Field.role, .needsSecondStep, .lastSignIn])]

    init(_ data: JSONValue) throws(Failure) {
        guard let needsSecondStep = data[Field.needsSecondStep].flag else { throw .unexpected }
        self.init(
            role: OperatorRole(rawValue: try data.needed(Field.role)), needsSecondStep: needsSecondStep,
            lastSignIn: data[Field.lastSignIn].moment
        )
    }
}

extension Connection {
    /// Asks the server about the operator who is signed in.
    public func operatorProfile() async throws -> OperatorProfile {
        try OperatorProfile(try await api(OperatorSession.profile))
    }
}
