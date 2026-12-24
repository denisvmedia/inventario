import Foundation

/// The server that the app uses, and the way to another one.
///
/// It is the only one that writes to the store. Create one per plane, and call `restore` before anything else.
public actor Connections {
    /// The connection in use. Everything that is kept for it goes under its scope, and what belongs to a person under
    /// the scope and the id of the account: after an expired session somebody else can sign in under the same scope.
    public struct Active: Sendable, Equatable {
        public let connection: Connection
        /// Nil when nobody is signed in.
        public let account: Account?
        public let scope: String

        public static func == (left: Active, right: Active) -> Bool {
            left.connection === right.connection && left.account == right.account && left.scope == right.scope
        }
    }

    /// How long the old server has to answer when its session ends.
    static let farewell = Duration.seconds(2.5)

    public nonisolated let plane: Plane
    public private(set) var active: Active? {
        didSet {
            if active != oldValue { listeners.values.forEach { $0.yield(active) } }
        }
    }

    private nonisolated let client: AppClient
    private nonisolated let clock: any Clock<Duration>
    private nonisolated let now: @Sendable () -> Date
    private let store: any SessionStore
    private var isRestored = false
    /// The connection that is being replaced. The store already has its successor, so nothing about it is written.
    private var leaving: Connection?
    /// The last change of the server or sign-out. The next one waits for it.
    private var change: Task<Void, any Error>?
    private var listeners: [UUID: AsyncStream<Active?>.Continuation] = [:]

    public init(plane: Plane, client: AppClient, store: any SessionStore) {
        self.init(plane: plane, client: client, store: store, clock: ContinuousClock())
    }

    init(
        plane: Plane = .inventory, client: AppClient, store: any SessionStore, clock: any Clock<Duration>,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.plane = plane
        self.client = client
        self.store = store
        self.clock = clock
        self.now = now
    }

    /// Opens the connection that the app used last. `Failure.storage` means that the store cannot be read now, for
    /// example before the first unlock of the device; then nothing is lost, and a later call can succeed.
    public func restore() throws {
        guard !isRestored else { return }
        active = try store.read().map(open)
        isRestored = true
    }

    /// The active connection, now and after each change.
    public func updates() -> AsyncStream<Active?> {
        let (stream, listener) = AsyncStream.makeStream(of: Active?.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listener.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
        listeners[id] = listener
        listener.yield(active)
        return stream
    }

    private func forget(_ id: UUID) {
        listeners[id] = nil
    }

    private func open(_ saved: SavedConnection) -> Active {
        let connection = Connection(
            to: saved.endpoint, on: plane, client: client, session: saved.session, keeper: self, clock: clock, now: now
        )
        return Active(connection: connection, account: saved.session?.account, scope: saved.scope)
    }
}

// MARK: - Changes

extension Connections {
    /// Finds out whether there is an Inventario server at the address. The active connection has no part in it.
    public nonisolated func check(_ endpoint: Endpoint) async throws {
        let connection = Connection(to: endpoint, on: plane, client: client, clock: clock, now: now)
        do {
            try await connection.probe()
        } catch {
            await connection.close()
            throw error
        }
        await connection.close()
    }

    /// Uses another server from now on. The session on the previous one ends. The caller has checked the address.
    public func select(_ endpoint: Endpoint) async throws {
        try await inOrder { connections in
            if connections.active?.connection.endpoint != endpoint { try await connections.replace(with: endpoint) }
        }
    }

    /// Ends the session of `current`. Does nothing when a change of the server has ended it already.
    public func signOut(of current: Active) async throws {
        try await inOrder { connections in
            if connections.active?.connection === current.connection {
                try await connections.replace(with: current.connection.endpoint)
            }
        }
    }

    /// Runs one change after the other. A change that has begun goes on when its caller is canceled.
    private func inOrder(_ work: @escaping @Sendable (isolated Connections) async throws -> Void) async throws {
        try restore()
        let previous = change
        let next = Task {
            _ = await previous?.result
            try await work(self)
        }
        change = next
        try await next.value
    }

    private func replace(with endpoint: Endpoint) async throws {
        let previous = active?.connection
        await previous?.beginSignOut()
        let fresh = SavedConnection(endpoint: endpoint, scope: UUID().uuidString, session: nil)
        // The device forgets the session before the server ends it. The other way round, a failed write would bring
        // back a session that no longer works.
        do {
            try store.write(fresh)
        } catch {
            await previous?.cancelSignOut()
            throw error
        }
        leaving = previous
        if let previous { await end(previous) }
        leaving = nil
        active = open(fresh)
    }

    /// A server that is offline or gone does not hold this up.
    private func end(_ connection: Connection) async {
        let limit = Task { [clock] in
            try await clock.sleep(for: Self.farewell)
            await connection.close()
        }
        try? await connection.revokeSession()
        limit.cancel()
        await connection.close()
    }
}

// MARK: - The session of the active connection

extension Connections: SessionKeeper {
    func refreshStarts(of connection: Connection) throws {
        // When the app ends before the new session is stored, the next start asks for the password.
        try save(nil, of: connection)
    }

    func sessionChanged(of connection: Connection, to session: Session?) throws {
        guard let current = active, current.connection === connection else { throw CancellationError() }
        let next = Active(connection: connection, account: session?.account, scope: current.scope)
        // A session that has ended is over even when the store cannot say so.
        if session == nil { active = next }
        try save(session, of: connection)
        active = next
    }

    private func save(_ session: Session?, of connection: Connection) throws {
        guard let current = active, current.connection === connection else { throw CancellationError() }
        guard connection !== leaving else { return }
        try store.write(SavedConnection(endpoint: connection.endpoint, scope: current.scope, session: session))
    }
}
