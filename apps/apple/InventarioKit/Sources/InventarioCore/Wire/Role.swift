/// What a person may do in an inventory.
public enum Role: String, CaseIterable, Codable, Sendable {
    case viewer, user, admin, owner

    /// The roles of an invitation, which makes nobody an owner.
    public static let invites: [Role] = [.viewer, .user, .admin]

    public var canWrite: Bool { self != .viewer }
    /// Changes the locations, the areas, the members and the settings.
    public var canManagePlaces: Bool { self == .admin || self == .owner }
    /// Deletes the inventory and makes other owners.
    public var isOwner: Bool { self == .owner }

    /// The roles that a person with this one gives to a member.
    public var gives: [Role] {
        switch self {
        case .owner: Role.allCases
        case .admin: [.viewer, .user, .admin]
        case .viewer, .user: []
        }
    }

    /// Whether the row of a member opens for a change. The `own` row of a member does not.
    public func canChange(member: Role?, own: Bool) -> Bool {
        canManagePlaces && !own && (member != .owner || isOwner)
    }
}
