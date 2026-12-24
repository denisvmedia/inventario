import Foundation
import Testing

@testable import InventarioCore

/// What a renewal does to the stored session.
@Suite(.timeLimit(.minutes(5)))
struct StoredRenewalTests {
    @Test
    func theStoredSessionIsGoneBeforeTheServerSeesARenewal() async throws {
        let held = Latch()
        let server = try await StubServer.renewing(held)
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }

        try await server.request(0)
        #expect(store.read() == (try SavedConnection(server, session: nil)))
        held.open()
        _ = try await reading.limitedValue

        #expect(store.read()?.session?.refresh == Secret("refresh-B"))
        #expect(store.read()?.scope == "scope")
    }

    @Test
    func aRenewalThatTheStoreCannotPrepareIsNotSent() async throws {
        let server = try await StubServer()
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        store.refuse(.everything)

        await #expect(throws: Failure.storage) { try await connections.connection.api(Things.list) }

        #expect(server.requests.isEmpty)
        #expect(await connections.active?.account == .sample)
    }

    @Test
    func aCanceledCallerKeepsTheRenewedSession() async throws {
        let held = Latch()
        let server = try await StubServer.renewing(held)
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let caller = Task { try await connection.api(Things.list) }
        try await server.request(0)

        caller.cancel()
        held.open()

        await #expect(throws: CancellationError.self) { try await caller.limitedValue }
        #expect(store.read()?.session?.refresh == Secret("refresh-B"))
        _ = try await connection.api(Things.list)
        #expect(server.targets == ["POST /api/v1/auth/refresh", "GET /api/v1/things"])
        #expect(try server.sent(1)["Authorization"] == "Bearer access-B")
    }

    @Test
    func aFailedWriteAfterARenewalCannotBringBackTheConsumedToken() async throws {
        let server = try await StubServer { $0.target.hasSuffix("refresh") ? .signedIn("B") : .json("{}") }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        store.refuse(.sessions)

        await #expect(throws: Failure.storage) { try await connections.connection.api(Things.list) }
        #expect(store.read()?.session == nil)
        #expect(await connections.active?.account == .sample)

        _ = try await connections.connection.api(Things.list)
        #expect(server.targets == ["POST /api/v1/auth/refresh", "GET /api/v1/things"])
        #expect(try server.sent(1)["Cookie"] == "refresh_token=refresh-B")
    }

    @Test
    func aServerThatCannotBeReachedDoesNotEndTheSession() async throws {
        let server = try await StubServer()
        let store = TestStore()
        let expired = Session.sample(isExpired: true)
        let connections = try await Connections.sample(server, session: expired, store: store)
        await server.stop()

        await #expect(throws: Failure.network) { try await connections.connection.api(Things.list) }
        await #expect(throws: Failure.network) { try await connections.connection.api(Things.list) }

        #expect(store.read()?.session == expired)
        #expect(await connections.active?.account == .sample)
    }

    @Test
    func anEndedSessionIsOverEvenWhenTheStoreCannotSaySo() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .hangUp
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)
        store.refuse(.everything)
        held.open()

        await #expect(throws: Failure.self) { try await reading.limitedValue }

        #expect(await connections.active?.account == nil)
        #expect(store.read()?.session == nil)
    }

    @Test
    func aLostAnswerToARenewalEndsTheSession() async throws {
        let server = try await StubServer { _ in .hangUp }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)

        await #expect(throws: Failure.network) { try await connections.connection.api(Things.list) }

        #expect(store.read() == (try SavedConnection(server, session: nil)))
        let active = try #require(await connections.active)
        #expect(active.account == nil)
        #expect(active.scope == "scope")
    }
}
