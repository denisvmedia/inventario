import Synchronization

/// What the app remembers between two starts.
public struct SavedConnection: Sendable, Equatable {
    public let endpoint: Endpoint
    /// A random id for everything that is kept for this server. A sign-out and a change of the server give a new one.
    /// It stays when a session expires, so that the same person finds their drafts after the next sign-in.
    public let scope: String
    public let session: Session?
    /// Whether the last session is over although nobody has signed out. It is also true while a session is renewed,
    /// because nothing is left of it when the app ends before the answer.
    public var hasEnded = false
}

/// Keeps the connection of one plane.
public protocol SessionStore: Sendable {
    /// Nil when no server was chosen. A value that cannot be read now is an error, and not a missing one.
    func read() throws -> SavedConnection?
    /// Either all of the value is stored, or an error is thrown and the store has what it had before.
    func write(_ value: SavedConnection) throws
    /// Forgets the value without reading it.
    func clear() throws
}

/// Keeps the connection until the app ends, for tests and previews.
public final class MemorySessionStore: SessionStore {
    private let value: Mutex<SavedConnection?>

    public init(_ value: SavedConnection? = nil) {
        self.value = Mutex(value)
    }

    public func read() -> SavedConnection? {
        value.withLock { $0 }
    }

    public func write(_ value: SavedConnection) {
        self.value.withLock { $0 = value }
    }

    public func clear() {
        value.withLock { $0 = nil }
    }
}
