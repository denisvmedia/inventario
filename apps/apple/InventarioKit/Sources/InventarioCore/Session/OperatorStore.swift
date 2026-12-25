/// Keeps the server of an operator, but never the session. The connection has the session in memory until the app ends,
/// because nothing in the app asks who holds the device.
struct OperatorStore: SessionStore {
    private let store: any SessionStore

    init(_ store: any SessionStore) {
        self.store = store
    }

    /// A stored session is erased before anybody goes on. If that fails, the store counts as one that cannot be read. A
    /// session that this version cannot parse has ended for `store`, but its tokens are still there.
    func read() throws -> SavedConnection? {
        guard let saved = try store.read() else { return nil }
        if saved.session != nil || saved.hasEnded { try write(saved) }
        return saved.withoutSession
    }

    func write(_ value: SavedConnection) throws {
        try store.write(value.withoutSession)
    }

    func clear() throws {
        try store.clear()
    }
}

extension SavedConnection {
    fileprivate var withoutSession: SavedConnection {
        SavedConnection(endpoint: endpoint, scope: scope, session: nil, hasEnded: hasEnded)
    }
}
