import Foundation
import Testing

@testable import InventarioCore

/// The changes after which the server ends every session of the account.
@Suite(.timeLimit(.minutes(5)))
struct NewSignInTests {
    private let old = Secret("Password1")
    private let new = Secret("Password2")

    /// A server that signs in with the session B after the change.
    private func server(
        login: @escaping @Sendable () async -> Reply = { .signedIn("B") }
    ) async throws -> StubServer {
        try await StubServer { request in
            request.target.hasSuffix("/auth/login") ? await login() : .json(#"{"message": "done"}"#)
        }
    }

    @Test
    func aNewPasswordSignsInAgain() async throws {
        let server = try await server()
        let keeper = TestKeeper()
        let connection = try Connection.sample(server, keeper: keeper)

        try await connection.changePassword(from: old, to: new)
        _ = try await connection.api(Things.list)

        #expect(server.targets == [
            "POST /api/v1/auth/change-password", "POST /api/v1/auth/login", "GET /api/v1/things"
        ])
        #expect(try server.sent(0).text == #"{"new_password":"Password2","current_password":"Password1"}"#)
        #expect(try server.sent(0)["Authorization"] == "Bearer access-A")
        #expect(try server.sent(1).text == #"{"email":"person@example.org","password":"Password2"}"#)
        #expect(try server.sent(1)["Authorization"] == nil)
        #expect(try server.sent(2)["Authorization"] == "Bearer access-B")
        #expect(keeper.events.count == 1)
        guard case .changed(let session?) = keeper.events.first else { throw Failure.unexpected }
        #expect(session.refresh == Secret("refresh-B"))
    }

    @Test
    func theFirstPasswordOfAnAccountNeedsNoOldOne() async throws {
        let server = try await server()

        try await Connection.sample(server).changePassword(from: nil, to: new)

        #expect(try server.sent(0).text == #"{"new_password":"Password2"}"#)
    }

    @Test
    func aSecondStepEndsAtItsCode() async throws {
        let server = try await server { .json(#"{"mfa_required": true, "mfa_token": "step"}"#) }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let connection = try await connections.connection

        try await connection.changePassword(from: old, to: new)

        let active = try #require(await connections.active)
        #expect(active.account == nil)
        #expect(active.connection === connection)
        #expect(active.secondStep == Secret("step"))
        #expect(store.read()?.session == nil)
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
    }

    @Test
    func theCodeFinishesTheSignIn() async throws {
        let server = try await StubServer { request in
            switch request.target {
            case "/api/v1/auth/login": .json(#"{"mfa_required": true, "mfa_token": "step"}"#)
            case "/api/v1/auth/login/mfa": .signedIn("C")
            default: .json("{}")
            }
        }
        let connections = try await Connections.sample(server)
        try await connections.connection.changePassword(from: old, to: new)

        let step = try #require(await connections.active?.secondStep)
        _ = try await connections.connection.verify(step, code: Secret("123456"), isBackup: false)

        let active = try #require(await connections.active)
        #expect(active.account == .sample)
        #expect(active.secondStep == nil)
    }

    @Test
    func aFailedSignInEndsTheSession() async throws {
        let server = try await server { .status(500) }
        let connections = try await Connections.sample(server)

        try await connections.connection.changePassword(from: old, to: new)

        let active = try #require(await connections.active)
        #expect(active.account == nil)
        #expect(active.hasEnded)
        #expect(active.secondStep == nil)
    }

    @Test(arguments: [
        (Reply.status(422, "Invalid password"), Failure.wrongPassword),
        (.status(400, #"{"errors": [{"code": "validation_password_common"}]}"#), .passwordCommon),
        (.status(500), .server)
    ])
    func aRefusalChangesNothing(reply: Reply, failure: Failure) async throws {
        let server = try await StubServer { _ in reply }
        let keeper = TestKeeper()
        let connection = try Connection.sample(server, keeper: keeper)

        await #expect(throws: failure) { try await connection.changePassword(from: old, to: new) }
        await #expect(throws: Never.self) { try await connection.current() }

        #expect(server.targets == ["POST /api/v1/auth/change-password"])
        #expect(keeper.events.isEmpty)
    }

    @Test
    func theChangeGoesOnWithoutItsCaller() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard !request.target.hasSuffix("change-password") else {
                await held.wait()
                return .json("{}")
            }
            return .signedIn("B")
        }
        let keeper = TestKeeper()
        let connection = try Connection.sample(server, keeper: keeper)
        let caller = Task { try await connection.changePassword(from: old, to: new) }
        try await server.request(0)
        caller.cancel()
        held.open()

        try await keeper.hears()
        #expect(keeper.events.count == 1)
    }

    /// The renewal would send the token that the change has ended, and the server would then end the new session. The
    /// call goes on with the new session, unless that belongs to somebody else.
    @Test(arguments: [("user", nil), ("another", Failure.expired)])
    func noRenewalComesInBetween(account: String, failure: Failure?) async throws {
        let held = Latch()
        let server = try await StubServer { request in
            switch request.target {
            case "/api/v1/auth/login":
                await held.wait()
                return .signedIn("B", account: account)
            case "/api/v1/things": return request["Authorization"] == "Bearer access-B" ? .json("{}") : .status(401)
            default: return .json("{}")
            }
        }
        let connection = try Connection.sample(server)
        let change = Task { try await connection.changePassword(from: old, to: new) }
        try await server.request(1)
        let call = Task { try await connection.api(Things.list) }
        try await server.request(2)
        try await connection.turn.hasLine(longerThan: 0)
        held.open()

        try await change.limitedValue
        do {
            _ = try await call.limitedValue
            #expect(failure == nil)
        } catch {
            #expect(error as? Failure == failure)
        }
        #expect(server.targets.count { $0.hasSuffix("things") } == (failure == nil ? 2 : 1))
        #expect(!server.targets.contains { $0.hasSuffix("refresh") })
    }

    /// The answer to the call comes only after the new sign-in.
    @Test
    func aCallThatIsUnderWayGoesOnWithTheNewSession() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard request.target.hasSuffix("things") else { return .signedIn("B") }
            guard request["Authorization"] == "Bearer access-A" else { return .json("{}") }
            await held.wait()
            return .status(401)
        }
        let connection = try Connection.sample(server)
        let call = Task { try await connection.api(Things.list) }
        try await server.request(0)

        try await connection.changePassword(from: old, to: new)
        held.open()

        _ = try await call.limitedValue
        #expect(try server.sent(3)["Authorization"] == "Bearer access-B")
        #expect(server.requests.count == 4)
    }

    /// A sign-in of the person themselves is a new beginning, also after a silent one.
    @Test
    func theNextSignInIsAnotherOne() async throws {
        let server = try await server()
        let connection = try Connection.sample(server)
        let first = try await connection.current()

        try await connection.changePassword(from: old, to: new)
        try await connection.latest(of: first)
        _ = try await connection.login(email: "person@example.org", password: new)

        await #expect(throws: Failure.expired) { try await connection.latest(of: first) }
    }

    @Test
    func anOldSessionIsRenewedBeforeTheChange() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("refresh") || request.target.hasSuffix("login") ? .signedIn("B") : .json("{}")
        }

        try await Connection.sample(server, session: .sample(isExpired: true)).changePassword(from: old, to: new)

        #expect(server.targets == [
            "POST /api/v1/auth/refresh", "POST /api/v1/auth/change-password", "POST /api/v1/auth/login"
        ])
        #expect(try server.sent(1)["Authorization"] == "Bearer access-B")
    }

    @Test(arguments: [
        ("123456", #"{"password":"Password1","totp_code":"123456"}"#),
        ("ab12-cd34", #"{"password":"Password1","backup_code":"ab12-cd34"}"#)
    ])
    func turningTheSecondStepOffSignsInAgain(code: String, expected: String) async throws {
        let server = try await server()
        let connection = try Connection.sample(server)

        try await connection.turnOffTwoStep(password: old, code: Secret(code))

        #expect(server.targets == ["POST /api/v1/auth/mfa/disable", "POST /api/v1/auth/login"])
        #expect(try server.sent(0).text == expected)
        #expect(try server.sent(1).text == #"{"email":"person@example.org","password":"Password1"}"#)
    }
}
