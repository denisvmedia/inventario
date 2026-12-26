import Foundation

/// A person who has access to an inventory.
public struct Member: Sendable, Equatable, Identifiable, Confidential {
    public let account: Account
    /// Nil for a role that this version does not know.
    public let role: Role?

    public var id: String { account.id }

    public init(account: Account, role: Role?) {
        self.account = account
        self.role = role
    }
}

extension Member: WireModel {
    enum Field: String {
        case role, user
        case id = "member_user_id"
    }

    static let schemas = [
        WireSchema("jsonapi.MembershipWithUserAttr", [Field.role, .user, .id]),
        WireSchema("jsonapi.MembershipUserView", [Account.Field.name, .email])
    ]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        let user = data[Field.user]
        self.init(
            account: Account(
                id: try data.needed(Field.id), name: user[Account.Field.name].text,
                email: user[Account.Field.email].text
            ),
            role: Role(rawValue: data[Field.role].text)
        )
    }
}

/// An invitation that nobody has used yet. Whoever has its token can join, so it is a secret.
public struct SentInvitation: Sendable, Equatable, Identifiable, Confidential {
    public static let longestEmail = 254

    public let id: String
    public let token: String
    /// Where the server has sent it. Nil for a link that the person shares.
    public let email: String?
    public let role: Role?
    /// The server takes it until then.
    public let expires: Date?

    public init(id: String, token: String, email: String?, role: Role?, expires: Date?) {
        self.id = id
        self.token = token
        self.email = email
        self.role = role
        self.expires = expires
    }
}

extension SentInvitation: WireModel {
    enum Field: String, CaseIterable {
        case token, role
        case email = "invitee_email"
        case expires = "expires_at"
    }

    static let schemas = [WireSchema("models.GroupInvite", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        let email = data[Field.email].text
        self.init(
            id: try row.needed("id"), token: try data.needed(Field.token), email: email.isBlank ? nil : email,
            role: Role(rawValue: data[Field.role].text), expires: data[Field.expires].moment
        )
    }
}

extension Connection {
    public func members(of inventory: Inventory) async throws -> [Member] {
        try await api(Members.list, inventory.id).rows().map { try Member($0) }
    }

    public func give(_ role: Role, to member: Member.ID, in inventory: Inventory) async throws {
        _ = try await api(
            Members.changeRole, inventory.id, member,
            body: ["data": ["type": "memberships", "attributes": ["role": .text(role.rawValue)]]]
        )
    }

    public func remove(_ member: Member.ID, from inventory: Inventory) async throws {
        do {
            _ = try await api(Members.remove, inventory.id, member)
        } catch Failure.missing {
            // The person has left by themselves.
        }
    }

    /// The invitations that still work.
    public func invitations(to inventory: Inventory) async throws -> [SentInvitation] {
        try await api(SentInvitations.list, inventory.id).rows().map { try SentInvitation($0) }
    }

    /// Creates an invitation. The server sends it to `email`, unless that is nil.
    public func invite(as role: Role, email: String?, to inventory: Inventory) async throws -> SentInvitation {
        var attributes: JSONObject = ["role": .text(role.rawValue)]
        attributes["email"] = email.map { .text($0.trimmed) }
        let answer = try await api(
            SentInvitations.create, inventory.id,
            body: ["data": ["type": "invites", "attributes": .object(attributes)]]
        )
        return try SentInvitation(answer["data"])
    }

    /// Sends the email of an invitation again. The link in it is a new one, and the old one stops working.
    public func sendAgain(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws {
        _ = try await api(SentInvitations.sendAgain, inventory.id, invitation)
    }

    public func withdraw(_ invitation: SentInvitation.ID, to inventory: Inventory) async throws {
        do {
            _ = try await api(SentInvitations.withdraw, inventory.id, invitation)
        } catch Failure.missing {
            // Somebody else has withdrawn it already.
        }
    }
}
