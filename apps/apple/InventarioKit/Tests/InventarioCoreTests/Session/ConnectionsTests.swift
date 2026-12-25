import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ConnectionsTests {
    // MARK: Starting

    @Test
    func anAppWithoutAServerHasNoConnection() async throws {
        let connections = Connections(client: .sample, store: MemorySessionStore(), clock: TestClock())
        try await connections.restore()

        #expect(await connections.active == nil)
        #expect(await connections.state == .noServer)
    }

    @Test
    func theServerAndTheAccountAreThereAfterARestart() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("login") ? .signedIn("A") : .json(#"{"public_scan": false, "plans": false}"#)
        }
        let store = TestStore()
        let first = Connections(client: .sample, store: store, clock: TestClock())
        try await first.check(Endpoint(server.address))
        try await first.select(Endpoint(server.address))
        _ = try await first.connection.login(email: "person@example.org", password: Secret("password"))
        let active = try #require(await first.active)

        let second = Connections(client: .sample, store: store, clock: TestClock())
        try await second.restore()

        let restored = try #require(await second.active)
        #expect(restored.connection.endpoint == active.connection.endpoint)
        #expect(restored.account == .sample)
        #expect(restored.scope == active.scope)
        _ = try await restored.connection.api(Things.list)
        #expect(server.requests.last?["Authorization"] == "Bearer access-A")
    }

    @Test(arguments: [Plane.inventory, .operator])
    func anEndedSessionIsKnownUntilTheNextSignIn(plane: Plane) async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") {
                return .signedIn("B", cookies: ["\(plane.cookie)=refresh-B; Path=/api/v1; HttpOnly"])
            }
            return request.target.hasSuffix("logout") ? .status(204) : .status(401)
        }
        let store = TestStore()
        try store.write(SavedConnection(server, session: .sample()))
        func start() async throws -> Connections {
            let connections = Connections(plane: plane, client: .sample, store: store, clock: TestClock())
            try await connections.restore()
            return connections
        }
        let first = try await start()
        #expect(await first.active?.hasEnded == false)
        await #expect(throws: Failure.expired) { try await first.connection.api(Things.list) }
        #expect(await first.active?.hasEnded == true)

        let second = try await start()
        #expect(await second.active?.hasEnded == true)
        _ = try await second.connection.login(email: "person@example.org", password: Secret("password"))
        #expect(await second.active?.hasEnded == false)
        #expect(try await start().active?.hasEnded == false)

        try await second.signOut(of: try #require(await second.active))
        #expect(await second.active?.account == nil)
        #expect(await second.active?.hasEnded == false)
        #expect(try await start().active?.hasEnded == false)
    }

    /// Otherwise the first renewal of an operator who acts as a person would write into the settings of that person.
    @Test
    func aRenewalKeepsTheMarkOfABorrowedSession() async throws {
        var active = try #require(await Connections.sample(StubServer()).active)
        active.isBorrowed = true

        let renewed = active.after(.sample("B"), hasEnded: false)
        let ended = active.after(nil, hasEnded: true)

        #expect(renewed == active)
        #expect(ended.isBorrowed)
        #expect(ended.hasEnded)
        #expect(ended.account == nil)
    }

    @Test
    func aStoreThatCannotBeReadIsNotTakenForAnEmptyOne() async throws {
        let store = LockedStore()
        let connections = Connections(client: .sample, store: store, clock: TestClock())

        await #expect(throws: Failure.storage) { try await connections.restore() }
        await #expect(throws: Failure.storage) { try await connections.select(Endpoint("https://example.org")) }
        #expect(await connections.active == nil)
        #expect(await connections.state == .unknown)
    }

    @Test
    func aStoreThatCanNeverBeReadCanBeReset() async throws {
        let store = LockedStore()
        let connections = Connections(client: .sample, store: store, clock: TestClock())
        await #expect(throws: Failure.storage) { try await connections.restore() }

        try await connections.reset()

        #expect(await connections.state == .noServer)
        try await connections.select(Endpoint("https://example.org"))
        #expect(try await connections.connection.endpoint == Endpoint("https://example.org"))
    }

    @Test
    func aResetThatFailsChangesNothing() async throws {
        let store = LockedStore(isBroken: true)
        let connections = Connections(client: .sample, store: store, clock: TestClock())

        await #expect(throws: Failure.storage) { try await connections.reset() }

        #expect(await connections.state == .unknown)
    }

    @Test
    func aResetLosesNothingWhenTheStoreCanBeRead() async throws {
        let server = try await StubServer()
        let store = TestStore()
        try store.write(SavedConnection(server, session: .sample()))
        let connections = Connections(client: .sample, store: store, clock: TestClock())

        try await connections.reset()
        #expect(await connections.active?.account == .sample)
        try await connections.reset()

        #expect(await connections.active?.account == .sample)
        #expect(store.read()?.session != nil)
    }

    private final class LockedStore: SessionStore {
        private let value: Watched<SavedConnection??>
        private let isBroken: Bool

        init(isBroken: Bool = false) {
            value = Watched(nil)
            self.isBroken = isBroken
        }

        func read() throws -> SavedConnection? {
            guard let value = value.value else { throw Failure.storage }
            return value
        }

        func write(_ new: SavedConnection) throws {
            try #require(value.value != nil, "Nothing may be written")
            value.change { $0 = new }
        }

        func clear() throws {
            if isBroken { throw Failure.storage }
            value.change { $0 = .some(nil) }
        }
    }

    @Test
    func aSignInThatCannotBeStoredDoesNotHappen() async throws {
        let server = try await StubServer { _ in .signedIn("A") }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: nil, store: store)
        store.refuse(.sessions)

        await #expect(throws: Failure.storage) {
            try await connections.connection.login(email: "person@example.org", password: Secret("password"))
        }

        #expect(await connections.active?.account == nil)
        await #expect(throws: Failure.expired) { try await connections.connection.api(Things.list) }
    }

    @Test
    func checkingAnotherServerLeavesTheActiveOneAlone() async throws {
        let (first, second) = (try await StubServer(), try await StubServer())
        let connections = try await Connections.sample(first)
        let active = await connections.active

        await #expect(throws: Failure.unexpected) { try await connections.check(Endpoint(second.address)) }

        #expect(await connections.active == active)
        #expect(first.requests.isEmpty)
        #expect(try second.sent(0)["Cookie"] == nil)
        #expect(try second.sent(0)["Authorization"] == nil)
        _ = try await connections.connection.api(Things.list)
    }

    // MARK: Listening

    @Test
    func everyChangeIsTold() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .signedIn("A") : .json("{}") }
        let connections = try await Connections.sample(server, session: nil)
        var updates = await connections.updates().makeAsyncIterator()

        #expect(try account(of: await updates.next()) == nil)
        _ = try await connections.connection.login(email: "person@example.org", password: Secret("password"))
        #expect(try account(of: await updates.next()) == .sample)
        try await connections.signOut(of: try #require(await connections.active))
        #expect(try account(of: await updates.next()) == nil)
    }

    private func account(of state: Connections.State?) throws -> Account? {
        guard case .active(let active) = state else { throw Failure.missing }
        return active.account
    }

    /// The app shows nothing before it knows whether there is a server.
    @Test
    func aStartWithoutAServerIsTold() async throws {
        let connections = Connections(client: .sample, store: MemorySessionStore(), clock: TestClock())
        var updates = await connections.updates().makeAsyncIterator()

        #expect(await updates.next() == .unknown)
        try await connections.restore()
        #expect(await updates.next() == .noServer)
    }

    // MARK: Connections of before

    @Test
    func aConnectionOfBeforeCannotChangeTheStore() async throws {
        let (first, second) = (try await StubServer { _ in .status(204) }, try await StubServer())
        let store = TestStore()
        let connections = try await Connections.sample(first, store: store)
        let previous = try await connections.connection
        try await connections.select(Endpoint(second.address))
        let (state, saved) = (await connections.state, store.read())

        await #expect(throws: CancellationError.self) {
            try await connections.sessionChanged(of: previous, to: .sample("B"))
        }
        await #expect(throws: CancellationError.self) { try await connections.sessionChanged(of: previous, to: nil) }
        await #expect(throws: CancellationError.self) { try await connections.refreshStarts(of: previous) }

        #expect(await connections.state == state)
        #expect(store.read() == saved)
    }
}
