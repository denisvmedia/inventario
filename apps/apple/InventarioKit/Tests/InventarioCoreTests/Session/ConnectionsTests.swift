import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct ConnectionsTests {
    // MARK: Starting

    @Test
    func anAppWithoutAServerHasNoConnection() async throws {
        let connections = Connections(client: .sample, store: MemorySessionStore(), clock: ContinuousClock())
        try await connections.restore()

        #expect(await connections.active == nil)
    }

    @Test
    func theServerAndTheAccountAreThereAfterARestart() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("login") ? .signedIn("A") : .json(#"{"public_scan": false, "plans": false}"#)
        }
        let store = TestStore()
        let first = Connections(client: .sample, store: store, clock: ContinuousClock())
        try await first.check(Endpoint(server.address))
        try await first.select(Endpoint(server.address))
        _ = try await first.connection.login(email: "person@example.org", password: Secret("password"))
        let active = try #require(await first.active)

        let second = Connections(client: .sample, store: store, clock: ContinuousClock())
        try await second.restore()

        let restored = try #require(await second.active)
        #expect(restored.connection.endpoint == active.connection.endpoint)
        #expect(restored.account == .sample)
        #expect(restored.scope == active.scope)
        _ = try await restored.connection.api(Things.list)
        #expect(server.requests.last?["Authorization"] == "Bearer access-A")
    }

    @Test
    func aStoreThatCannotBeReadIsNotTakenForAnEmptyOne() async throws {
        let store = LockedStore()
        let connections = Connections(client: .sample, store: store, clock: ContinuousClock())

        await #expect(throws: Failure.storage) { try await connections.restore() }
        await #expect(throws: Failure.storage) { try await connections.select(Endpoint("https://example.org")) }
        #expect(await connections.active == nil)
    }

    private struct LockedStore: SessionStore {
        func read() throws -> SavedConnection? { throw Failure.storage }
        func write(_ value: SavedConnection) throws { Issue.record("Nothing may be written") }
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
        #expect(second.requests[0]["Cookie"] == nil)
        #expect(second.requests[0]["Authorization"] == nil)
        _ = try await connections.connection.api(Things.list)
    }

    // MARK: Listening

    @Test
    func everyChangeIsTold() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .signedIn("A") : .json("{}") }
        let connections = try await Connections.sample(server, session: nil)
        var updates = await connections.updates().makeAsyncIterator()

        #expect(try #require(await updates.next())?.account == nil)
        _ = try await connections.connection.login(email: "person@example.org", password: Secret("password"))
        #expect(try #require(await updates.next())?.account == .sample)
        try await connections.signOut(of: try #require(await connections.active))
        #expect(try #require(await updates.next())?.account == nil)
    }
}
