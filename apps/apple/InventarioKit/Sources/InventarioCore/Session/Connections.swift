import Foundation
import Synchronization

/// The server that the app uses, and the way to another one. Call `restore` before anything else.
///
/// It is the only one that writes to the store. An app gets the one of its plane from `stored(on:client:)`.
public actor Connections {
    /// The connection in use. Everything that is kept for it goes under its scope, and what belongs to a person under
    /// the scope and the id of the account: after an expired session somebody else can sign in under the same scope.
    public struct Active: Sendable, Equatable {
        public let connection: Connection
        /// Nil when nobody is signed in.
        public let account: Account?
        public let scope: String
        /// Whether nobody is signed in because the session is over. It is false after a sign-out, and it is still true
        /// after a restart of the app.
        public let hasEnded: Bool
        /// Whether an operator of the server acts as the account. Such a session leaves no trace of the operator in
        /// the settings of the person, and it can neither sign out nor choose another server.
        public internal(set) var isBorrowed = false
        /// A separate temporary tree for the inventory of an operator's support session.
        package internal(set) var folders = AccountFolders.ofThisApp
        /// Stands for the password in the second step, when the app has signed in by itself and the server asks for the
        /// code. A restart of the app forgets it.
        public internal(set) var secondStep: Secret?

        /// The same connection after its session has changed.
        func after(_ session: Session?, hasEnded: Bool) -> Active {
            Active(
                connection: connection, account: session?.account, scope: scope, hasEnded: hasEnded,
                isBorrowed: isBorrowed, folders: folders
            )
        }

        public static func == (left: Active, right: Active) -> Bool {
            left.connection === right.connection && left.account == right.account && left.scope == right.scope
                && left.hasEnded == right.hasEnded && left.isBorrowed == right.isBorrowed
                && left.secondStep == right.secondStep
        }
    }

    /// What the app knows about its server.
    public enum State: Sendable, Equatable {
        /// Nothing yet: `restore` has not succeeded.
        case unknown
        /// No server was chosen.
        case noServer
        case active(Active)
    }

    /// How long the old server has to answer when its session ends.
    static let farewell = Duration.seconds(2.5)

    private static let stored = Mutex<[Plane: Connections]>([:])

    public nonisolated let plane: Plane
    public private(set) var state = State.unknown {
        didSet {
            if state != oldValue { listeners.values.forEach { $0.yield(state) } }
        }
    }
    /// Nil also before `restore`. `state` tells the two apart.
    public var active: Active? { if case .active(let active) = state { active } else { nil } }

    private nonisolated let client: AppClient
    private nonisolated let clock: any Clock<Duration>
    private nonisolated let now: @Sendable () -> Date
    private let store: any SessionStore
    /// The connection that is being replaced. The store already has its successor, so nothing about it is written.
    private var leaving: Connection?
    private var replacing = false
    private let support = SupportSessions()
    /// The last change of the server or sign-out. The next one waits for it.
    private var change: Task<Void, any Error>?
    private var listeners: [UUID: AsyncStream<State>.Continuation] = [:]
    /// Asked before an account signs in.
    private var admits: @Sendable (DataOwner) async -> Bool = { _ in true }
    /// Told when the device has forgotten a server or a session because the person wanted that.
    private var forgets: @Sendable () async -> Void = {}

    /// The connections of this app, kept in the Keychain. Operators need a PIN to keep a session. There is one
    /// for each plane, and later calls return it, too: two of them would renew one session with the same token, and the
    /// server ends every session of an account that sends a used one.
    public static func stored(on plane: Plane, client: AppClient) -> Connections {
        stored.withLock { stored in
            if let connections = stored[plane] { return connections }
            // Nothing can be on its way before there are connections.
            if stored.isEmpty { TemporaryFile.removeLeftovers() }
            let keychain = KeychainSessionStore(plane: plane)
            let connections = Connections(
                plane: plane, client: client,
                store: plane == .operator ? OperatorStore(keychain) { try LockStore.ofThisApp.read() != nil } : keychain
            )
            stored[plane] = connections
            return connections
        }
    }

    /// For tests and previews, which bring a store of their own.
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

    /// Apply a PIN change in order with sign-in, renewal, and sign-out.
    package func lockChanged() throws {
        try (store as? OperatorStore)?.lockChanged()
    }

    /// Opens the connection that the app used last. `Failure.storage` means that the store cannot be read now, for
    /// example before the first unlock of the device; then nothing is lost, and a later call can succeed.
    public func restore() throws {
        guard state == .unknown else { return }
        state = try store.read().map { .active(open($0)) } ?? .noServer
    }

    /// Forgets the server and the session without reading them. This is the way out when `restore` fails each time, and
    /// the person has to confirm it. When the store can be read after all, this restores the connection and nothing is
    /// lost.
    public func reset() async throws {
        guard state == .unknown, (try? restore()) == nil else { return }
        try store.clear()
        state = .noServer
        await forgets()
    }

    /// The state, now and after each change.
    public func updates() -> AsyncStream<State> {
        let (stream, listener) = AsyncStream.makeStream(of: State.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listener.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
        listeners[id] = listener
        listener.yield(state)
        return stream
    }

    private func forget(_ id: UUID) {
        listeners[id] = nil
    }

    /// `admits` is asked before an account signs in, and can take as long as a person thinks about it. Its task is
    /// canceled when the sign-in or its server has gone. When the answer is no, the new session ends on the server, and
    /// the sign-in with `SignInResult.declined`.
    public func askBeforeSignIn(_ admits: @escaping @Sendable (DataOwner) async -> Bool) {
        self.admits = admits
    }

    /// `forgets` runs after each sign-out and each change of the server, as soon as the device has forgotten the old
    /// session. The server can still take some seconds then. A session that ends in another way is not forgotten.
    public func whenForgotten(_ forgets: @escaping @Sendable () async -> Void) {
        self.forgets = forgets
    }

    private func open(_ saved: SavedConnection) -> Active {
        let connection = Connection(
            to: saved.endpoint, on: plane, client: client, session: saved.session, keeper: self, clock: clock, now: now
        )
        return Active(
            connection: connection, account: saved.session?.account, scope: saved.scope, hasEnded: saved.hasEnded
        )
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

    /// Signs out for a person who cannot open the app, so nothing may have restored the connection yet. When it cannot
    /// be read, forgetting it is what the person has agreed to.
    public func signOutFromOutside() async throws {
        if (try? restore()) == nil { try await reset() }
        // `reset` keeps a session that it can read after all.
        if let active { try await signOut(of: active) }
    }

    /// Returns when no sign-in, no sign-out, no change of the server and no call that can need a renewal of the session
    /// is under way. The answer to a sign-in or a renewal is lost when the system suspends the app in the middle of it,
    /// and then the person has to sign in again. So an app that leaves the screen asks the system for time until this
    /// returns. A download counts, too: when the server refuses its link, the question for a new one can need a
    /// renewal.
    public func settled() async {
        var ended: Task<Void, any Error>?
        repeat {
            ended = change
            _ = await ended?.result
            await active?.connection.settled()
        } while change != ended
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
        replacing = true
        defer { replacing = false }
        let previous = active?.connection
        await previous?.beginSignOut()
        await support.end()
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
        await forgets()
        if let previous { await end(previous) }
        leaving = nil
        state = .active(open(fresh))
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

extension Connections: SignInKeeper {
    func refreshStarts(of connection: Connection) throws {
        // When the app ends before the new session is stored, the next start asks for the password.
        try save(nil, of: connection)
    }

    func sessionChanged(of connection: Connection, to session: Session?) throws {
        let active = try active(of: connection)
        // A connection that is being replaced ends with a sign-out.
        let next = State.active(active.after(session, hasEnded: session == nil && connection !== leaving))
        // A session that has ended is over even when the store cannot say so.
        if session == nil {
            state = next
            if plane == .operator { Task { await support.end() } }
        }
        if active.isBorrowed {
            state = next
            return
        }
        try save(session, of: connection)
        state = next
    }

    func sessionEnded(of connection: Connection, needing code: Secret) throws {
        let scope = try scope(of: connection)
        guard connection !== leaving else { return }
        var next = Active(connection: connection, account: nil, scope: scope, hasEnded: true)
        next.secondStep = code
        state = .active(next)
        try save(nil, of: connection)
    }

    func admits(_ account: Account, to connection: Connection) async -> Bool {
        guard let scope = try? scope(of: connection) else { return false }
        return await admits(DataOwner(scope: scope, account: account.id))
    }

    private func save(_ session: Session?, of connection: Connection) throws {
        let scope = try scope(of: connection)
        guard connection !== leaving else { return }
        try store.write(
            SavedConnection(endpoint: connection.endpoint, scope: scope, session: session, hasEnded: session == nil)
        )
    }

    private func scope(of connection: Connection) throws -> String { try active(of: connection).scope }

    private func active(of connection: Connection) throws -> Active {
        guard let active, active.connection === connection else { throw CancellationError() }
        return active
    }
}

// MARK: - Operators acting as users

extension Connections {
    package func act(as user: String, on connection: Connection) async throws -> Borrowed {
        guard plane == .operator, !replacing, active?.connection === connection, active?.account != nil
        else { throw CancellationError() }
        let session = try await support.start(user, from: connection, client: client, clock: clock)
        guard !replacing, active?.connection === connection, active?.account != nil else {
            await support.end(scope: session.active.scope)
            throw CancellationError()
        }
        return session
    }

    package func endActing(_ session: Borrowed) async {
        await support.end(scope: session.active.scope)
    }

    package func unsentWhileActing() async -> Int { await support.unsent() }

    /// The new connection has an independent session and never writes to the app's store.
    func openBorrowed(_ session: Session, at endpoint: Endpoint, folders: AccountFolders) -> Active {
        let connection = Connection(
            to: endpoint, on: .inventory, client: client, session: session, keeper: self, clock: clock
        )
        let next = Active(
            connection: connection, account: session.account, scope: UUID().uuidString, hasEnded: false,
            isBorrowed: true, folders: folders
        )
        state = .active(next)
        return next
    }

    func closeBorrowed(_ borrowed: Active, expired: Bool) async {
        await borrowed.connection.beginSignOut()
        await end(borrowed.connection)
        state = .active(borrowed.after(nil, hasEnded: expired))
    }
}

#if DEBUG
extension Connections {
    /// Makes the app new on this device, for tests that start it. The next `restore` finds nothing.
    public static func forgetInstallation() {
        try? FileManager.default.removeItem(at: Installation.ofThisApp.mark)
    }
}
#endif
