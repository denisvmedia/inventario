import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct OperatorSessionsTests {
    /// What the app keeps on the device, with every value that was ever written.
    private final class Device: SessionStore {
        private let log: Watched<[SavedConnection]>

        init(_ value: SavedConnection) { log = Watched([value]) }

        var written: ArraySlice<SavedConnection> { log.value.dropFirst() }
        func read() -> SavedConnection? { log.value.last }
        func write(_ value: SavedConnection) { log.change { $0.append(value) } }
        func clear() {}
    }

    /// The connections of an admin app that has used the server of `device` before.
    private func office(
        _ device: any SessionStore, clock: any Clock<Duration> = TestClock()
    ) async throws -> Connections {
        let connections = Connections(plane: .operator, client: .sample, store: OperatorStore(device), clock: clock)
        try await connections.restore()
        return connections
    }

    private func signIn(to connections: Connections) async throws {
        let result = try await connections.connection.login(email: "ops@example.org", password: Secret("password"))
        #expect(result == .signedIn(.operator))
    }

    @Test
    func anOperatorSignsInAtTheBackOfficeAndTheSessionIsRenewedThere() async throws {
        let server = try await StubServer { request in
            // The first session is over at once, so the next call renews it.
            request.target.hasSuffix("login") ? .operator("old", lifetime: 0) : .operator("new")
        }
        let connections = try await office(Device(SavedConnection(server, session: nil)))

        try await signIn(to: connections)
        #expect(await connections.active?.account?.role == "platform_admin")
        _ = try await connections.connection.api(Things.create, body: ["name": "Office"])

        #expect(server.targets == [
            "POST /api/v1/backoffice/auth/login", "POST /api/v1/backoffice/auth/refresh", "POST /api/v1/things"
        ])
        #expect(try server.sent(0).text == #"{"email":"ops@example.org","password":"password"}"#)
        #expect(try server.sent(1)["Cookie"] == "backoffice_refresh_token=refresh-old")
        #expect(try server.sent(1)["Origin"] == server.address)
        #expect(try server.sent(2)["Authorization"] == "Bearer access-new")
        #expect(try server.sent(2)["Cookie"] == "backoffice_refresh_token=refresh-new")
        for request in server.requests { #expect(request["X-CSRF-Token"] == nil) }
    }

    /// The server renews a session only for its own public address.
    @Test
    func aRenewalFromAnotherAddressEndsTheSession() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("login") ? .operator("old", lifetime: 0) : .status(403, "Invalid origin")
        }
        let device = Device(try SavedConnection(server, session: nil))
        let connections = try await office(device)
        try await signIn(to: connections)

        await #expect(throws: Failure.forbidden) { try await connections.connection.operatorProfile() }

        // The next start says so, too.
        for office in [connections, try await office(device)] {
            let active = try #require(await office.active)
            #expect(active.account == nil && active.hasEnded)
        }
        try await signIn(to: connections)
    }

    @Test
    func theDeviceNeverHasTheSessionWithoutAPIN() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("login") ? .operator("old", lifetime: 0) : .operator("new")
        }
        let device = Device(try SavedConnection(server, session: nil))
        let connections = try await office(device)

        try await signIn(to: connections)
        _ = try await connections.connection.api(Things.list)

        #expect(await connections.active?.account == .operator)
        #expect(!device.written.isEmpty)
        #expect(device.written.allSatisfy { $0.session == nil && $0.scope == "scope" })

        // The next start knows the server only, and nobody has ended the session there.
        let active = try #require(await office(device).active)
        #expect(active.connection.endpoint.address == server.address + "/api/v1")
        #expect(active.account == nil && !active.hasEnded)
    }

    @Test
    func aPINStoresTheRenewedSessionAndRoleForTheNextStart() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("login") ? .operator("old", lifetime: 0) : .operator("renewed")
        }
        let device = Device(try SavedConnection(server, session: nil))
        func launch() async throws -> Connections {
            let store = OperatorStore(device) { true }
            let office = Connections(plane: .operator, client: .sample, store: store)
            try await office.restore()
            return office
        }
        let connections = try await launch()
        try await signIn(to: connections)
        _ = try await connections.connection.api(Things.list)
        let restarted = try await launch()
        #expect(await restarted.active?.account == .operator)
        _ = try await restarted.connection.api(Things.list)
        #expect(try server.sent(3)["Cookie"] == "backoffice_refresh_token=refresh-renewed")
        #expect(try server.sent(3)["Origin"] == server.address)
        #expect(try server.sent(3)["X-CSRF-Token"] == nil)
    }

    @Test
    func onlyAPINKeepsTheOperatorSignedIn() async throws {
        let server = try await StubServer { _ in .operator("running") }
        let device = Device(try SavedConnection(server, session: nil))
        let pin = Watched(false)
        let store = OperatorStore(device) { pin.value }
        let connections = Connections(plane: .operator, client: .sample, store: store)
        try await connections.restore()
        try await signIn(to: connections)
        #expect(device.read()?.session == nil)

        pin.change { $0 = true }
        try await connections.lockChanged()
        #expect(device.read()?.session?.account == .operator)
        pin.change { $0 = false }
        try await connections.lockChanged()
        #expect(device.read()?.session == nil)
        #expect(await connections.active?.account == .operator)
        #expect(try await office(device).active?.account == nil)
    }

    @Test
    func aSessionThatIsFoundIsErasedAndNotUsed() async throws {
        let server = try await StubServer()
        let device = Device(try SavedConnection(server, session: .sample()))

        let connections = try await office(device)

        #expect(await connections.active?.account == nil)
        #expect(await connections.active?.scope == "scope")
        #expect(device.read() == (try SavedConnection(server, session: nil)))
        await #expect(throws: Failure.expired) { try await connections.connection.api(Things.list) }
        #expect(server.requests.isEmpty)
    }

    @Test
    func nobodyGoesOnWhileASessionCannotBeErased() async throws {
        let server = try await StubServer()
        let device = TestStore()
        try device.write(SavedConnection(server, session: .sample()))
        device.refuse(.everything)
        let connections = Connections(plane: .operator, client: .sample, store: OperatorStore(device))

        await #expect(throws: Failure.storage) { try await connections.restore() }
        #expect(await connections.state == .unknown)

        device.refuse(.nothing)
        try await connections.restore()
        #expect(await connections.active?.account == nil)
        #expect(device.read()?.session == nil)
    }

    @Test
    func aStoreThatCannotBeReadIsEmptyAfterAReset() async throws {
        let server = try await StubServer()
        let device = TestStore()
        try device.write(SavedConnection(server, session: .sample()))
        device.refuse(.everything)
        let connections = Connections(plane: .operator, client: .sample, store: OperatorStore(device))
        await #expect(throws: Failure.storage) { try await connections.restore() }

        try await connections.reset()

        #expect(await connections.state == .noServer)
        #expect(device.read() == nil)
    }

    @Test
    func anotherServerEndsTheSessionOnThePreviousOne() async throws {
        let first = try await StubServer { $0.target.hasSuffix("login") ? .operator("A") : .status(204) }
        let second = try await StubServer()
        let connections = try await office(Device(SavedConnection(first, session: nil)))
        try await signIn(to: connections)

        try await connections.select(Endpoint(second.address))

        #expect(first.targets.last == "POST /api/v1/backoffice/auth/logout")
        #expect(try first.sent(1)["Cookie"] == "backoffice_refresh_token=refresh-A")
        #expect(try first.sent(1)["Authorization"] == "Bearer access-A")
        let active = try #require(await connections.active)
        #expect(active.connection.endpoint == (try Endpoint(second.address)))
        #expect(active.account == nil)
        #expect(second.requests.isEmpty)
    }

    @Test
    func signingOutEndsTheSessionOnTheServer() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .operator("A") : .status(204) }
        let connections = try await office(Device(SavedConnection(server, session: nil)))
        try await signIn(to: connections)

        try await connections.signOut(of: try #require(await connections.active))

        #expect(server.targets.last == "POST /api/v1/backoffice/auth/logout")
        #expect(try server.sent(1)["Cookie"] == "backoffice_refresh_token=refresh-A")
        let active = try #require(await connections.active)
        #expect(active.account == nil && !active.hasEnded)
    }

    @Test
    func signingOutWorksWithoutTheServer() async throws {
        let server = try await StubServer { _ in .operator("A") }
        let connections = try await office(Device(SavedConnection(server, session: nil)))
        try await signIn(to: connections)
        let previous = try await connections.connection
        await server.stop()

        try await connections.signOut(of: try #require(await connections.active))

        #expect(await connections.active?.account == nil)
        await #expect(throws: CancellationError.self) { try await previous.operatorProfile() }
    }

    @Test
    func aServerThatSaysNothingDoesNotHoldUpTheSignOut() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .operator("A") : .silence }
        let clock = TestClock()
        let connections = try await office(Device(SavedConnection(server, session: nil)), clock: clock)
        try await signIn(to: connections)
        let active = try #require(await connections.active)

        let end = Task { try await connections.signOut(of: active) }
        try await server.request(1)
        try await clock.hasSleeper(for: Connections.farewell)
        clock.advance(by: Connections.farewell)
        try await end.limitedValue

        #expect(await connections.active?.account == nil)
    }
}

extension Account {
    fileprivate static let `operator` = Account(
        id: "operator", name: "Operator", email: "ops@example.org", role: "platform_admin"
    )
}

extension Reply {
    /// The answer to the sign-in of an operator, with tokens that have `name` at their end.
    fileprivate static func `operator`(_ name: String, lifetime: Int = 900) -> Reply {
        .json(
            """
            {"access_token": "access-\(name)", "expires_in": \(lifetime), "token_type": "Bearer",
             "user": {"id": "operator", "name": "Operator", "email": "ops@example.org", "role": "platform_admin"}}
            """,
            headers: ["Set-Cookie: backoffice_refresh_token=refresh-\(name); Path=/api/v1/backoffice; HttpOnly"]
        )
    }
}
