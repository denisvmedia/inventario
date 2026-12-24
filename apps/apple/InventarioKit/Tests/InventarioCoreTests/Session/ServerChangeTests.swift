import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct ServerChangeTests {
    @Test
    func anotherServerEndsTheSessionOnThePreviousOne() async throws {
        let (first, second) = (try await StubServer { _ in .status(204) }, try await StubServer())
        let store = TestStore()
        let connections = try await Connections.sample(first, store: store)
        let previous = try await connections.connection

        try await connections.select(Endpoint(second.address))

        #expect(first.targets == ["POST /api/v1/auth/logout"])
        #expect(first.requests[0]["Cookie"] == "refresh_token=refresh-A")
        #expect(first.requests[0]["Authorization"] == "Bearer access-A")
        #expect(first.requests[0]["X-CSRF-Token"] == "csrf-A")
        let active = try #require(await connections.active)
        #expect(active.connection.endpoint.address == second.address + "/api/v1")
        #expect(active.account == nil)
        #expect(active.scope != "scope")
        #expect(store.read() == (try SavedConnection(second, scope: active.scope, session: nil)))
        await #expect(throws: CancellationError.self) { try await previous.api(Things.list) }
        #expect(second.requests.isEmpty)
    }

    @Test
    func anotherPortOfTheSameHostCancelsAnUploadAndGetsNoSession() async throws {
        let first = try await StubServer { $0.target.hasSuffix("things") ? .silence : .json("{}") }
        let second = try await StubServer()
        let connections = try await Connections.sample(first)
        let connection = try await connections.connection
        let folder = try Folder()
        try Data("content".utf8).write(to: folder.file("photo"))
        let file = UploadFile(folder.file("photo"), name: "p", mimeType: "image/png")
        let upload = Task { try await connection.upload([file], with: Things.create) }
        try await first.request(0)

        try await connections.select(Endpoint(second.address))

        await #expect(throws: CancellationError.self) { try await upload.limitedValue }
        await #expect(throws: Failure.expired) { try await connections.connection.api(Things.list) }
        _ = try await connections.connection.ask(Things.create)
        #expect(second.requests.count == 1)
        for header in ["Authorization", "Cookie", "X-CSRF-Token"] { #expect(second.requests[0][header] == nil) }
    }

    @Test
    func aSecondChangeWaitsForTheFirst() async throws {
        let held = Latch()
        let first = try await StubServer { _ in
            await held.wait()
            return .status(204)
        }
        let (second, third) = (try await StubServer(), try await StubServer())
        let connections = try await Connections.sample(first)
        let change = Task { try await connections.select(Endpoint(second.address)) }
        try await first.request(0)
        let next = Task.immediate { try await connections.select(Endpoint(third.address)) }
        // The actor has taken up the second change when it answers this.
        #expect(await connections.active?.account == .sample)

        held.open()
        try await change.limitedValue
        try await next.limitedValue

        #expect(try await connections.connection.endpoint == Endpoint(third.address))
        #expect(first.requests.count == 1)
    }

    @Test
    func theSameServerAgainChangesNothing() async throws {
        let server = try await StubServer()
        let connections = try await Connections.sample(server)
        let active = await connections.active

        try await connections.select(Endpoint(server.address + "/api/v1/"))

        #expect(await connections.active == active)
        #expect(server.requests.isEmpty)
    }

    @Test
    func aServerChangeThatCannotBeStoredKeepsTheSession() async throws {
        let (first, second) = (try await StubServer(), try await StubServer())
        let store = TestStore()
        let connections = try await Connections.sample(first, store: store)
        let (active, saved) = (await connections.active, store.read())
        store.refuse(.everything)

        await #expect(throws: Failure.storage) { try await connections.select(Endpoint(second.address)) }

        #expect(first.requests.isEmpty)
        #expect(store.read() == saved)
        #expect(await connections.active == active)
        _ = try await connections.connection.api(Things.list)
        #expect(first.targets == ["GET /api/v1/things"])
    }

    @Test
    func aServerThatDoesNotAnswerCanBeLeft() async throws {
        let (first, second) = (try await StubServer { _ in .silence }, try await StubServer())
        let clock = TestClock()
        let connections = try await Connections.sample(first, clock: clock)
        let change = Task { try await connections.select(Endpoint(second.address)) }
        try await first.request(0)
        try await clock.hasSleeper(for: .seconds(2.5))

        clock.advance(by: .seconds(2.5))

        try await change.limitedValue
        #expect(try await connections.connection.endpoint == Endpoint(second.address))
    }

    @Test
    func aServerThatIsGoneCanBeLeft() async throws {
        let (first, second) = (try await StubServer(), try await StubServer())
        let connections = try await Connections.sample(first)
        await first.stop()

        try await connections.select(Endpoint(second.address))

        #expect(try await connections.connection.endpoint == Endpoint(second.address))
    }

    @Test
    func anAddressThatIsNoLongerAServerCanBeLeft() async throws {
        let first = try await StubServer { _ in .status(404, "<html></html>") }
        let second = try await StubServer()
        let connections = try await Connections.sample(first)

        try await connections.select(Endpoint(second.address))

        #expect(try await connections.connection.endpoint == Endpoint(second.address))
    }

    @Test
    func aLateRenewalDoesNotStoreTheServerThatIsBeingLeft() async throws {
        let held = Latch()
        let (first, second) = (try await StubServer.renewing(held), try await StubServer())
        let store = TestStore()
        let connections = try await Connections.sample(first, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }
        try await first.request(0)
        let change = Task { try await connections.select(Endpoint(second.address)) }
        try await store.forgets("scope")

        held.open()
        try await change.limitedValue

        await #expect(throws: CancellationError.self) { try await reading.limitedValue }
        let active = try #require(await connections.active)
        #expect(active.connection.endpoint == (try Endpoint(second.address)))
        #expect(store.read() == (try SavedConnection(second, scope: active.scope, session: nil)))
        #expect(first.targets == ["POST /api/v1/auth/refresh", "POST /api/v1/auth/logout"])
        #expect(first.requests[1]["Cookie"] == "refresh_token=refresh-B")
    }
}
