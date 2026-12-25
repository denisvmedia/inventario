/// A person as the server knows them.
public struct Account: Sendable, Hashable {
    public let id: String
    public let name: String
    public let email: String
    /// What an operator of the server may do. Other accounts have none here.
    public let role: String

    public init(id: String, name: String, email: String, role: String = "") {
        self.id = id
        self.name = name
        self.email = email
        self.role = role
    }
}

/// The email address of a person has no place in a log.
extension Account: Confidential {}

extension Account {
    /// The name, or the email of an account without one.
    public var displayName: String { name.isBlank ? email : name }

    /// Up to two letters that stand in for a picture.
    public var initials: String {
        displayName.split { " .@".contains($0) }.prefix(2).map { $0.prefix(1).uppercased() }.joined()
    }
}

extension Account: WireModel {
    enum Field: String {
        case id, name, email, role
    }

    static let schemas = [
        WireSchema("models.User", [Field.id, .name, .email]),
        WireSchema("apiserver.BackofficeProfile", [Field.id, .name, .email, .role])
    ]

    init(_ data: JSONValue) throws(Failure) {
        self.init(
            id: try data.needed(Field.id), name: data[Field.name].text, email: data[Field.email].text,
            role: data[Field.role].text
        )
    }

    /// The form of the server's answer, to keep the account with its session.
    var stored: JSONValue {
        [
            Field.id.rawValue: .text(id), Field.name.rawValue: .text(name), Field.email.rawValue: .text(email),
            Field.role.rawValue: .text(role)
        ]
    }
}
