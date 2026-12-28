import Synchronization

/// The last write is kept in memory even without a PIN. Turning the lock on can then save the running session.
/// Always ask the lock store itself, also on launch before any view has observed a change.
final class OperatorStore: SessionStore {
    private let store: any SessionStore
    private let hasPIN: @Sendable () throws -> Bool
    private let last = Mutex<SavedConnection?>(nil)

    init(_ store: any SessionStore, hasPIN: @escaping @Sendable () throws -> Bool = { false }) {
        self.store = store
        self.hasPIN = hasPIN
    }

    func read() throws -> SavedConnection? {
        try last.withLock { last in
            guard var saved = try store.read() else { return nil }
            if try !hasPIN(), saved.session != nil || saved.hasEnded {
                // A session that this version cannot parse counts as ended but may still contain tokens.
                saved = saved.withoutSession
                try store.write(saved)
            }
            last = saved
            return saved
        }
    }

    func write(_ value: SavedConnection) throws {
        try last.withLock { last in
            try store.write(hasPIN() ? value : value.withoutSession)
            last = value
        }
    }

    func lockChanged() throws {
        try last.withLock { last in
            if let last { try store.write(hasPIN() ? last : last.withoutSession) }
        }
    }

    func clear() throws {
        try last.withLock { last in
            try store.clear()
            last = nil
        }
    }
}

extension SavedConnection {
    fileprivate var withoutSession: SavedConnection {
        SavedConnection(endpoint: endpoint, scope: scope, session: nil, hasEnded: hasEnded)
    }
}
