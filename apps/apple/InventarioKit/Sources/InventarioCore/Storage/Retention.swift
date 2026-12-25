/// Decides which data may stay on the device each time the state of the connections changes.
///
/// Only a sign-in, a sign-out and another server delete something. A start without a session deletes nothing: the
/// session can be over because the server was restored or the password changed, and the same person comes back.
struct Retention: Sendable {
    /// The scope of the state before.
    private var last: String?

    /// Nil when everything stays.
    mutating func kept(after state: Connections.State) -> Set<Kept>? {
        guard case .active(let active) = state else { return nil }
        defer { last = active.scope }
        if let owner = active.owner { return [.account(owner)] }
        guard let last, last != active.scope else { return nil }
        return [.scope(active.scope)]
    }
}
