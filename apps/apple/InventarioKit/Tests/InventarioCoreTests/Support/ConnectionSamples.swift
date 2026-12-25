import Foundation
import Testing

@testable import InventarioCore

extension Session {
    /// A session whose tokens have `name` at their end.
    static func sample(_ name: String = "A", isExpired: Bool = false) -> Session {
        Session(
            account: .sample, access: Secret("access-\(name)"), refresh: Secret("refresh-\(name)"),
            csrf: Secret("csrf-\(name)"), expiresAt: isExpired ? .distantPast : Date(timeIntervalSinceNow: 900)
        )
    }
}

extension Account {
    static let sample = Account(id: "user", name: "Person", email: "person@example.org")
}

extension SavedConnection {
    init(_ server: StubServer, scope: String = "scope", session: Session?, hasEnded: Bool = false) throws {
        self.init(endpoint: try Endpoint(server.address), scope: scope, session: session, hasEnded: hasEnded)
    }
}

/// The clock of a sample stands still, so a slow machine does not run into a limit.
extension Connection {
    static func sample(
        _ server: StubServer, prefix: String = "", on plane: Plane = .inventory, session: Session? = .sample(),
        keeper: (any SessionKeeper)? = nil, clock: any Clock<Duration> = TestClock()
    ) throws -> Connection {
        Connection(
            to: try Endpoint(server.address + prefix), on: plane, client: .sample, session: session, keeper: keeper,
            clock: clock
        )
    }
}

extension StubServer {
    /// A server that renews a session when `held` is open.
    static func renewing(_ held: Latch) async throws -> StubServer {
        try await StubServer { request in
            guard request.target.hasSuffix("refresh") else { return .json("{}") }
            await held.wait()
            return .signedIn("B")
        }
    }
}

extension Connections {
    /// The connections of an app that has used `server` before.
    static func sample(
        _ server: StubServer, session: Session? = .sample(), store: TestStore = TestStore(),
        clock: any Clock<Duration> = TestClock()
    ) async throws -> Connections {
        try store.write(SavedConnection(server, session: session))
        let connections = Connections(client: .sample, store: store, clock: clock)
        try await connections.restore()
        return connections
    }

    var connection: Connection {
        get throws { try #require(active).connection }
    }
}

/// Writes down what a connection says about its session.
final class TestKeeper: SessionKeeper {
    enum Event: Equatable {
        case starts
        case changed(Session?)
        case ended(code: Secret)
    }

    private let log = Watched<[Event]>([])
    private let onStart: @Sendable (Connection) async -> Void
    private let onChange: @Sendable () async -> Void

    init(
        onStart: @escaping @Sendable (Connection) async -> Void = { _ in },
        onChange: @escaping @Sendable () async -> Void = {}
    ) {
        self.onStart = onStart
        self.onChange = onChange
    }

    var events: [Event] { log.value }

    /// Waits until the connection has said something.
    func hears() async throws {
        try await log.first { !$0.isEmpty }
    }

    func refreshStarts(of connection: Connection) async {
        log.change { $0.append(.starts) }
        await onStart(connection)
    }

    func sessionChanged(of connection: Connection, to session: Session?) async {
        log.change { $0.append(.changed(session)) }
        await onChange()
    }

    func sessionEnded(of connection: Connection, needing code: Secret) async {
        log.change { $0.append(.ended(code: code)) }
    }
}

/// A store that can refuse values.
final class TestStore: SessionStore {
    enum Refusal {
        case nothing, sessions, everything
    }

    private let state = Watched<(value: SavedConnection?, refusal: Refusal)>((nil, .nothing))

    func refuse(_ refusal: Refusal) {
        state.change { $0.refusal = refusal }
    }

    func read() -> SavedConnection? { state.value.value }

    /// Waits until a sign-out or a change of the server has been stored.
    func forgets(_ scope: String) async throws {
        try await state.first { $0.value?.scope != scope }
    }

    func write(_ value: SavedConnection) throws {
        try state.change { state in
            guard state.refusal == .nothing || state.refusal == .sessions && value.session == nil else {
                throw Failure.storage
            }
            state.value = value
        }
    }

    func clear() { state.change { $0.value = nil } }
}

extension Reply {
    /// The answer to a sign-in or a renewal, with tokens that have `name` at their end.
    static func signedIn(
        _ name: String, cookies: [String]? = nil, lifetime: Int = 900, account: String = "user"
    ) -> Reply {
        let cookies = cookies ?? ["refresh_token=refresh-\(name); Path=/api/v1; HttpOnly"]
        return .json(
            """
            {"access_token": "access-\(name)", "csrf_token": "csrf-\(name)", "expires_in": \(lifetime),
             "token_type": "Bearer", "user": {"id": "\(account)", "name": "Person", "email": "person@example.org"}}
            """,
            headers: cookies.map { "Set-Cookie: \($0)" }
        )
    }
}
