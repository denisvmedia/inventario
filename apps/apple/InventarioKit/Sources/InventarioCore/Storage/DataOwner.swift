/// Whose data something on the device is. Two people on one server have nothing in common, and neither has one person
/// on two servers.
public struct DataOwner: Sendable, Hashable, Codable {
    /// `Connections.Active.scope`, which is new after each sign-out and each change of the server.
    public let scope: String
    public let account: String

    public init(scope: String, account: String) {
        self.scope = scope
        self.account = account
    }
}

extension Connections.Active {
    /// Nil when nobody is signed in.
    public var owner: DataOwner? { account.map { DataOwner(scope: scope, account: $0.id) } }
}

/// What stays on the device when the data of everybody else goes.
public enum Kept: Sendable, Hashable {
    case account(DataOwner)
    /// Everything of a sign-in, for whoever it is.
    case scope(String)
}
