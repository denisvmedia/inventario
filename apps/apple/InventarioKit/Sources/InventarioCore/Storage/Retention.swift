/// Decides which data may stay on the device each time the state of the connections changes.
///
/// Only a sign-in, a sign-out and another server delete something. A session that has ended deletes nothing, also at
/// the next start: the server was restored or the password changed, and the same person comes back.
struct Retention: Sendable {
    /// The scope of the state before.
    private var last: String?

    /// Nil when everything stays.
    mutating func kept(after state: Connections.State) -> Set<Kept>? {
        guard case .active(let active) = state else { return nil }
        defer { last = active.scope }
        if let owner = active.owner { return [.account(owner)] }
        // A start tells the two apart by the store: the app can end while a sign-out waits for the server, and what the
        // question has promised to delete is still there.
        let isSignedOut = last.map { $0 != active.scope } ?? !active.hasEnded
        return isSignedOut ? [.scope(active.scope)] : nil
    }
}
