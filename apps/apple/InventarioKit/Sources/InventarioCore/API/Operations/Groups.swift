/// The inventories of the account, which the server calls groups.
enum Groups {
    static let list = APIOperation(.get, "/groups")
    static let create = APIOperation(.post, "/groups")
}

/// An invitation to an inventory of somebody else.
enum Invitations {
    static let read = APIOperation(.get, "/invites/{token}")
    static let accept = APIOperation(.post, "/invites/{token}/accept")
}

/// What the server knows about the account.
enum Profile {
    static let read = APIOperation(.get, "/auth/me")
}
