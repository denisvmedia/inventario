import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct SignOutTests {
    @Test
    func signingOutKeepsTheServerAndForgetsTheAccount() async throws {
        let server = try await StubServer { _ in .status(204) }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        _ = try await connections.connection.api(Things.list)

        try await connections.signOut(of: try #require(await connections.active))

        #expect(server.targets == ["GET /api/v1/things", "POST /api/v1/auth/logout"])
        // The kept connection can be dead, and then nobody would notice that the session lives on.
        #expect(server.requests.map(\.connection) == [1, 2])
        let active = try #require(await connections.active)
        #expect(active.connection.endpoint == (try Endpoint(server.address)))
        #expect(active.account == nil)
        #expect(active.scope != "scope")
        #expect(store.read()?.session == nil)
    }

    @Test
    func signingOutWaitsForAServerChange() async throws {
        let held = Latch()
        let first = try await StubServer { _ in
            await held.wait()
            return .status(204)
        }
        let second = try await StubServer()
        let connections = try await Connections.sample(first)
        let active = try #require(await connections.active)
        let change = Task { try await connections.select(Endpoint(second.address)) }
        try await first.request(0)
        let end = Task { try await connections.signOut(of: active) }

        held.open()
        try await change.limitedValue
        try await end.limitedValue

        #expect(try await connections.connection.endpoint == Endpoint(second.address))
        #expect(first.requests.count == 1)
        #expect(second.requests.isEmpty)
    }

    @Test
    func aSignOutThatCannotBeStoredCanBeTriedAgain() async throws {
        let server = try await StubServer()
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let active = try #require(await connections.active)
        store.refuse(.everything)

        await #expect(throws: Failure.storage) { try await connections.signOut(of: active) }
        #expect(await connections.active == active)
        #expect(store.read()?.session != nil)
        #expect(server.requests.isEmpty)
        _ = try await active.connection.api(Things.list)

        store.refuse(.nothing)
        try await connections.signOut(of: active)
        #expect(server.targets == ["GET /api/v1/things", "POST /api/v1/auth/logout"])
        #expect(await connections.active?.account == nil)
        #expect(store.read()?.session == nil)
    }

    @Test
    func signingOutRevokesTheTokenOfARenewalThatIsUnderWay() async throws {
        let held = Latch()
        let server = try await StubServer.renewing(held)
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let active = try #require(await connections.active)
        let reading = Task { try await active.connection.api(Things.list) }
        try await server.request(0)
        let end = Task { try await connections.signOut(of: active) }
        try await store.forgets("scope")

        held.open()
        try await end.limitedValue

        await #expect(throws: CancellationError.self) { try await reading.limitedValue }
        #expect(server.targets == ["POST /api/v1/auth/refresh", "POST /api/v1/auth/logout"])
        #expect(try server.sent(1)["Cookie"] == "refresh_token=refresh-B")
        #expect(try server.sent(1)["X-CSRF-Token"] == "csrf-B")
        #expect(store.read()?.session == nil)
        #expect(await connections.active?.account == nil)
    }

    /// A renewal can fail in the middle of a sign-out. The person has asked for the end, so nothing has to explain it.
    @Test
    func aSessionThatEndsDuringASignOutHasNotEndedByItself() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .status(204)
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let active = try #require(await connections.active)
        let end = Task { try await connections.signOut(of: active) }
        try await server.request(0)

        try await connections.sessionChanged(of: active.connection, to: nil)

        #expect(await connections.active?.account == nil)
        #expect(await connections.active?.hasEnded == false)
        #expect(store.read()?.hasEnded == false)
        held.open()
        try await end.limitedValue
        #expect(await connections.active?.hasEnded == false)
    }

    @Test
    func theAppCanWaitUntilTheServerKnowsOfASignOut() async throws {
        let (held, answered) = (Latch(), Watched(false))
        let server = try await StubServer { _ in
            await held.wait()
            answered.change { $0 = true }
            return .status(204)
        }
        let connections = try await Connections.sample(server)
        let active = try #require(await connections.active)
        let end = Task { try await connections.signOut(of: active) }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return answered.value
        }
        // The actor has taken up the wait when it answers this.
        #expect(await connections.active == active)
        held.open()

        #expect(await waiting.value)
        try await end.limitedValue
    }

    @Test
    func cancelingTheCallerDoesNotStopASignOut() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .status(204)
        }
        let connections = try await Connections.sample(server)
        let active = try #require(await connections.active)
        let end = Task { try await connections.signOut(of: active) }
        try await server.request(0)

        end.cancel()
        held.open()
        try await end.limitedValue

        #expect(await connections.active?.account == nil)
    }

    /// The app lock goes with the session. The server can take its time.
    @Test
    func tellsThatTheDeviceHasForgottenTheSession() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .status(204)
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let active = try #require(await connections.active)
        let forgotten = Watched<[Bool]>([])
        await connections.whenForgotten { forgotten.change { $0.append(store.read()?.session == nil) } }

        store.refuse(.everything)
        await #expect(throws: Failure.storage) { try await connections.signOut(of: active) }
        #expect(forgotten.value.isEmpty)

        store.refuse(.nothing)
        let end = Task { try await connections.signOut(of: active) }
        _ = try await forgotten.first { !$0.isEmpty }
        #expect(await connections.active == active, "The server has not answered yet")
        held.open()
        try await end.limitedValue
        #expect(forgotten.value == [true])

        try await connections.select(Endpoint("https://example.org"))
        #expect(forgotten.value == [true, true])
    }

    /// Whoever has forgotten the PIN of the app lock gets into the app without it, so no session may be left.
    @Test(arguments: [0, 1, 2])
    func aSignOutFromOutsideLeavesNoSession(failures: Int) async throws {
        let server = try await StubServer { _ in .status(204) }
        let store = try ShyStore(SavedConnection(server, session: .sample()), failures: failures)
        let connections = Connections(client: .sample, store: store, clock: TestClock())
        let forgotten = Watched(0)
        await connections.whenForgotten { forgotten.change { $0 += 1 } }

        try await connections.signOutFromOutside()

        #expect(await connections.state != .unknown)
        #expect(await connections.active?.account == nil)
        #expect(try store.read()?.session == nil)
        #expect(forgotten.value == 1)
    }

    /// Cannot be read the first times.
    private final class ShyStore: SessionStore {
        private let state: Watched<(value: SavedConnection?, failures: Int)>

        init(_ value: SavedConnection, failures: Int) { state = Watched((value, failures)) }

        func read() throws -> SavedConnection? {
            try state.change { state in
                if state.failures > 0 {
                    state.failures -= 1
                    throw Failure.storage
                }
                return state.value
            }
        }

        func write(_ value: SavedConnection) { state.change { $0.value = value } }

        func clear() { state.change { $0.value = nil } }
    }

    @Test
    func aSessionThatEndsByItselfIsNotForgotten() async throws {
        let server = try await StubServer { _ in .status(401) }
        let connections = try await Connections.sample(server)
        let forgotten = Watched(0)
        await connections.whenForgotten { forgotten.change { $0 += 1 } }

        await #expect(throws: Failure.expired) { try await connections.connection.api(Things.list) }

        #expect(await connections.active?.hasEnded == true)
        #expect(forgotten.value == 0)
    }
}
