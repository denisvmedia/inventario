import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct RenewalTests {
    @Test
    func oneRenewalServesAllCallsAndGivesTheNewTokens() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard request.target.hasSuffix("refresh") else { return .json("{}") }
            await held.wait()
            return .signedIn("B")
        }
        let connection = try Connection.sample(server, session: .sample(isExpired: true))
        let calls = (0..<5).map { _ in Task { try await connection.api(Things.create) } }
        let refresh = try await server.request(0)
        held.open()
        for call in calls { _ = try await call.limitedValue }

        #expect(refresh.target == "/api/v1/auth/refresh")
        #expect(refresh["Cookie"] == "refresh_token=refresh-A")
        #expect(refresh["X-CSRF-Token"] == "csrf-A")
        #expect(refresh["Authorization"] == nil)
        #expect(refresh.body.isEmpty)
        #expect(server.requests.count == 6)
        for request in server.requests.dropFirst() {
            #expect(request["Authorization"] == "Bearer access-B")
            #expect(request["Cookie"] == "refresh_token=refresh-B")
            #expect(request["X-CSRF-Token"] == "csrf-B")
        }
    }

    @Test(arguments: [(14, true), (16, false)])
    func aSessionIsRenewedWhenLessThanFifteenSecondsRemain(rest: Int, isRenewed: Bool) async throws {
        let server = try await StubServer { $0.target.hasSuffix("refresh") ? .signedIn("B") : .json("{}") }
        let start = Date(timeIntervalSince1970: 1_000_000)
        let session = Session(
            account: .sample, access: Secret("a"), refresh: Secret("r"), csrf: Secret("c"),
            expiresAt: start.addingTimeInterval(TimeInterval(rest))
        )
        let connection = Connection(
            to: try Endpoint(server.address), on: .inventory, client: .sample, session: session, now: { start }
        )
        _ = try await connection.api(Things.list)

        #expect(server.targets.contains("POST /api/v1/auth/refresh") == isRenewed)
    }

    @Test
    func aRefusedCallIsSentAgainWithANewSessionOnce() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            return request["Authorization"] == "Bearer access-B" ? .json(#"{"ok": true}"#) : .status(401)
        }

        #expect(try await Connection.sample(server).api(Things.create)["ok"].flag == true)
        #expect(server.targets == ["POST /api/v1/things", "POST /api/v1/auth/refresh", "POST /api/v1/things"])
    }

    /// The token of the old session is used up, and a second renewal with it would end every session of the account.
    @Test
    func aRefusalThatArrivesAfterARenewalUsesItsSession() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            if request["Authorization"] == "Bearer access-B" { return .json("{}") }
            if request.method == "POST" { await held.wait() }
            return .status(401)
        }
        let connection = try Connection.sample(server)
        let late = Task { try await connection.api(Things.create) }
        try await server.request(0)
        _ = try await connection.api(Things.list)

        held.open()
        _ = try await late.limitedValue

        #expect(server.targets == [
            "POST /api/v1/things", "GET /api/v1/things", "POST /api/v1/auth/refresh", "GET /api/v1/things",
            "POST /api/v1/things"
        ])
    }

    /// A session has expired, and somebody else has signed in on the same connection.
    @Test
    func aCallIsNotRepeatedWithTheSessionOfSomebodyElse() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") {
                return .json(
                    #"{"access_token": "other", "csrf_token": "c", "expires_in": 900, "user": {"id": "other"}}"#,
                    headers: ["Set-Cookie: refresh_token=other"]
                )
            }
            if request.method == "POST", request.target.hasSuffix("things") { await held.wait() }
            return .status(401)
        }
        let connection = try Connection.sample(server)
        let late = Task { try await connection.api(Things.create) }
        try await server.request(0)
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        _ = try await connection.login(email: "other@example.org", password: Secret("password"))

        held.open()

        await #expect(throws: CancellationError.self) { try await late.limitedValue }
        #expect(server.targets.count { $0 == "POST /api/v1/things" } == 1)
    }

    @Test
    func aSecondRefusalIsTheAnswer() async throws {
        let server = try await StubServer { $0.target.hasSuffix("refresh") ? .signedIn("B") : .status(401) }

        await #expect(throws: Failure.credentials) { try await Connection.sample(server).api(Things.list) }
        #expect(server.requests.count == 3)
    }

    /// The server takes a refresh token once. A second one with the same token ends every session of the account.
    @Test(arguments: [
        Reply.hangUp, .json(""), .json("{"), .json("{}"), .status(500), .status(502), .status(307),
        .signedIn("B", cookies: [])
    ])
    func anAmbiguousAnswerToARenewalCannotReplayTheToken(reply: Reply) async throws {
        let server = try await StubServer { _ in reply }
        let connection = try Connection.sample(server, session: .sample(isExpired: true))

        await #expect(throws: Failure.self) { try await connection.api(Things.list) }
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }

        #expect(server.targets == ["POST /api/v1/auth/refresh"])
    }

    @Test
    func aRefusedRenewalMeansThatTheSessionHasExpired() async throws {
        let server = try await StubServer { _ in .status(401, "Invalid refresh token") }

        await #expect(throws: Failure.expired) {
            try await Connection.sample(server, session: .sample(isExpired: true)).api(Things.list)
        }
    }

    @Test
    func anOperatorRenewsTheSessionAtTheBackOffice() async throws {
        let server = try await StubServer { request in
            guard request.target.hasSuffix("refresh") else { return .json("{}") }
            return .json(
                #"{"access_token": "new", "expires_in": 900, "user": {"id": "op", "role": "platform_admin"}}"#,
                headers: ["Set-Cookie: backoffice_refresh_token=refresh-new; Path=/api/v1/backoffice/auth"]
            )
        }
        let session = Session(
            account: .sample, access: Secret("old"), refresh: Secret("refresh-old"), csrf: nil, expiresAt: .distantPast
        )
        let connection = try Connection.sample(server, on: .operator, session: session)
        _ = try await connection.api(Things.create)
        try await connection.revokeSession()

        #expect(server.targets == [
            "POST /api/v1/backoffice/auth/refresh", "POST /api/v1/things", "POST /api/v1/backoffice/auth/logout"
        ])
        #expect(server.requests[0]["Cookie"] == "backoffice_refresh_token=refresh-old")
        #expect(server.requests[1]["Authorization"] == "Bearer new")
        #expect(server.requests[2]["Cookie"] == "backoffice_refresh_token=refresh-new")
        for request in server.requests {
            #expect(request["Origin"] == server.address)
            #expect(request["X-CSRF-Token"] == nil)
        }
    }

    /// A kept connection that is dead would swallow the renewal, and nobody could tell whether the server has seen
    /// it.
    @Test
    func aRenewalUsesAConnectionOfItsOwn() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            return request["Authorization"] == "Bearer access-B" ? .json("{}") : .status(401)
        }
        _ = try await Connection.sample(server).api(Things.list)

        #expect(server.requests.map(\.connection) == [1, 2, 1])
    }

    @Test
    func aSessionWithoutARefreshTokenIsNeverRenewed() async throws {
        let server = try await StubServer { _ in .status(401) }
        let session = Session(
            account: .sample, access: Secret("a"), refresh: nil, csrf: Secret("c"), expiresAt: .distantFuture
        )
        let connection = try Connection.sample(server, session: session)

        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }

        #expect(server.targets == ["GET /api/v1/things"])
        #expect(server.requests[0]["Cookie"] == nil)
    }
}
