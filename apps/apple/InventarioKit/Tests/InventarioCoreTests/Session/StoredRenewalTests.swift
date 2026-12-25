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
        #expect(store.read() == (try SavedConnection(server, session: nil, hasEnded: true)))
        held.open()
        _ = try await reading.limitedValue

        #expect(store.read()?.session?.refresh == Secret("refresh-B"))
        #expect(store.read()?.scope == "scope")
        #expect(store.read()?.hasEnded == false)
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
        #expect(store.read()?.session == nil)

        store.refuse(.nothing)
        _ = try await connections.connection.api(Things.list)
        #expect(store.read()?.session?.refresh == Secret("refresh-B"))
        #expect(server.requests.count == 3)
    }

    /// The server has not used the token, so the old session goes back into the store.
    @Test
    func anOldSessionThatCannotBePutBackIsStoredLater() async throws {
        let isRefused = Watched(true)
        let server = try await StubServer { request in
            request.target.hasSuffix("refresh") ? .status(429) : isRefused.value ? .status(401) : .json("{}")
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let session = store.read()?.session
        store.refuse(.sessions)

        await #expect(throws: Failure.rateLimited) { try await connections.connection.api(Things.list) }
        #expect(store.read()?.session == nil)

        store.refuse(.nothing)
        isRefused.change { $0 = false }
        _ = try await connections.connection.api(Things.list)
        #expect(session != nil)
        #expect(store.read()?.session == session)
    }

    /// The token of the session is used up then, and the server ends every session of an account that sends it again.
    @Test
    func aCallDuringARenewalStoresNothing() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard request.target.hasSuffix("refresh") else {
                return request.method == "GET" ? .json("{}") : .status(401)
            }
            if request["Cookie"] == "refresh_token=refresh-A" { return .signedIn("B") }
            await held.wait()
            return .signedIn("C")
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        store.refuse(.sessions)
        await #expect(throws: Failure.storage) { try await connection.api(Things.list) }
        let writing = Task { try await connection.api(Things.create) }
        try await server.request(2)
        store.refuse(.nothing)

        let reading = Task { try await connection.api(Things.list) }

        _ = try await reading.limitedValue
        #expect(try server.sent(3)["Authorization"] == "Bearer access-B")
        #expect(store.read() == (try SavedConnection(server, session: nil, hasEnded: true)))
        held.open()
        await #expect(throws: Failure.credentials) { try await writing.limitedValue }
        #expect(store.read()?.session?.refresh == Secret("refresh-C"))
    }

    @Test
    func aCallDoesNotWaitForASignInToStoreTheSession() async throws {
        let held = Latch()
        defer { held.open() }
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") { await held.wait() }
            return request.target.hasSuffix("refresh") ? .signedIn("B") : .json("{}")
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        store.refuse(.sessions)
        await #expect(throws: Failure.storage) { try await connection.api(Things.list) }
        let signIn = Task { try await connection.login(email: "person@example.org", password: Secret("password")) }
        try await server.request(1)

        let reading = Task { try await connection.api(Things.list) }

        _ = try await reading.limitedValue
        signIn.cancel()
    }

    /// A screen can hold a connection longer than anybody holds the connections.
    @Test
    func aRenewalIsAlsoStoredWhenNobodyHoldsTheConnections() async throws {
        let server = try await StubServer { $0.target.hasSuffix("refresh") ? .signedIn("B") : .json("{}") }
        let store = TestStore()
        func open() async throws -> Connection {
            try await Connections.sample(server, session: .sample(isExpired: true), store: store).connection
        }
        let connection = try await open()

        _ = try await connection.api(Things.list)

        #expect(store.read()?.session?.refresh == Secret("refresh-B"))
        await connection.close()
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

        #expect(store.read() == (try SavedConnection(server, session: nil, hasEnded: true)))
        let active = try #require(await connections.active)
        #expect(active.account == nil)
        #expect(active.hasEnded)
        #expect(active.scope == "scope")
    }

    @Test
    func theAppCanWaitUntilARenewalIsStored() async throws {
        let held = Latch()
        let server = try await StubServer.renewing(held)
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return store.read()?.session
        }
        // The actor has taken up the wait when it answers this.
        #expect(await connections.active?.account == .sample)
        held.open()

        #expect(await waiting.value?.access == Secret("access-B"))
        _ = try await reading.limitedValue
        await connections.settled()
    }

    /// The server refuses the session only after the app has begun to wait.
    @Test
    func theAppCanWaitForACallThatNeedsARenewal() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            guard request["Authorization"] == "Bearer access-A" else { return .json("{}") }
            await held.wait()
            return .status(401)
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return (store.read()?.session, server.requests.count)
        }
        #expect(await connections.active?.account == .sample)
        held.open()

        let (session, requests) = await waiting.value
        #expect(session?.access == Secret("access-B"))
        #expect(requests == 3)
        _ = try await reading.limitedValue
    }
}

extension StoredRenewalTests {
    /// The server refuses the link of a picture, and then the session for the question that follows.
    @Test
    func theAppCanWaitForAPictureThatNeedsARenewal() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            if request.target.hasSuffix("sig=expired") {
                await held.wait()
                return .status(401)
            }
            if request.target.contains("/files/download/") { return .picture() }
            return request["Authorization"] == "Bearer access-A" ? .status(401) : .json(Links.answer("photo"))
        }
        let (store, folder) = (TestStore(), try Folder())
        let connections = try await Connections.sample(server, store: store)
        let cache = FileCache(in: folder.url, for: "home", from: try await connections.connection)
        let loading = Task { try await cache.picture(of: .sample(signature: "expired"), .row) }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return (store.read()?.session, server.requests.count)
        }
        #expect(await connections.active?.account == .sample)
        held.open()

        let (session, requests) = await waiting.value
        #expect(session?.access == Secret("access-B"))
        #expect(requests == 5)
        #expect(try await loading.limitedValue != nil)
    }

    @Test
    func theAppCanWaitForADownload() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .picture()
        }
        let folder = try Folder()
        let connections = try await Connections.sample(server)
        let connection = try await connections.connection
        let loading = Task { try await connection.fetch(Files.original, at: Links.original("a"), to: folder.file("a")) }
        try await server.request(0)
        let waiting = Task.immediate {
            await connections.settled()
            return try folder.names
        }
        #expect(await connections.active?.account == .sample)
        held.open()

        #expect(try await waiting.limitedValue == ["a"])
        _ = try await loading.limitedValue
    }
}
