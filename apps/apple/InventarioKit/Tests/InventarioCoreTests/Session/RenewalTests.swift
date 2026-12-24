import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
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

    /// The server counts the requests before it looks at the token.
    @Test(arguments: Plane.allCases)
    func aServerThatIsAskedTooOftenDoesNotEndTheSession(plane: Plane) async throws {
        let isBusy = Watched(true)
        let server = try await StubServer { request in
            guard request.target.hasSuffix("refresh") else { return .json("{}") }
            return isBusy.value ? .status(429, "Rate limit exceeded. Please try again later.") : .signedIn(
                "B", cookies: ["\(plane.cookie)=refresh-B"]
            )
        }
        let session = Session.sample(isExpired: true)
        let keeper = TestKeeper()
        let connection = try Connection.sample(server, on: plane, session: session, keeper: keeper)

        await #expect(throws: Failure.rateLimited) { try await connection.api(Things.list) }
        #expect(keeper.events == [.starts, .changed(session)])

        isBusy.change { $0 = false }
        _ = try await connection.api(Things.list)
        #expect(try server.sent(1)["Cookie"] == "\(plane.cookie)=refresh-A")
        #expect(server.requests.last?["Authorization"] == "Bearer access-B")
    }

    /// The back office can be meant for another address. That does not change by itself, so only a new sign-in helps.
    @Test(arguments: Plane.allCases)
    func aRenewalThatIsForbiddenEndsTheSession(plane: Plane) async throws {
        let server = try await StubServer { _ in .status(403, "Invalid origin") }
        let connection = try Connection.sample(server, on: plane, session: .sample(isExpired: true))

        await #expect(throws: Failure.forbidden) { try await connection.api(Things.list) }
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }

        #expect(server.requests.count == 1)
    }

    /// The answer can come long after the suspension of the app.
    @Test
    func requestsAboutTheSessionHaveOnlyALimitForEverything() async throws {
        let server = try await StubServer { _ in .silence }
        let clock = TestClock()
        let connection = try Connection.sample(server, session: .sample(isExpired: true), clock: clock)
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(60))
        #expect(clock.rests.count == 1)
        clock.advance(by: .seconds(60))
        await #expect(throws: Failure.network) { try await reading.limitedValue }

        let signIn = Task { try await connection.login(email: "a", password: Secret("b")) }
        try await server.request(1)
        try await clock.hasSleeper(for: .seconds(60))
        #expect(clock.rests.count == 1)
        clock.advance(by: .seconds(60))
        await #expect(throws: Failure.network) { try await signIn.limitedValue }

        let signedIn = try Connection.sample(server, clock: clock)
        let signOut = Task { try await signedIn.revokeSession() }
        try await server.request(2)
        try await clock.hasSleeper(for: .seconds(60))
        #expect(clock.rests.count == 1)
        clock.advance(by: .seconds(60))
        await #expect(throws: Unanswered.failed(.network, left: true)) { try await signOut.limitedValue }
    }

    /// With a session it would try to end it on the server.
    @Test
    func aClosedConnectionHasForgottenItsSession() async throws {
        let server = try await StubServer { _ in .json("{}") }
        let connection = try Connection.sample(server)

        await connection.close()

        await #expect(throws: Never.self) { try await connection.revokeSession() }
        #expect(server.requests.isEmpty)
    }

    /// The two would otherwise hold each other in memory for good.
    @Test
    func aClosedConnectionLetsGoOfItsKeeper() async throws {
        let connection: Connection
        weak var held: TestKeeper?
        do {
            let keeper = TestKeeper()
            held = keeper
            connection = try Connection.sample(try await StubServer(), keeper: keeper)
        }
        #expect(held != nil)

        await connection.close()

        #expect(held == nil)
    }

    @Test
    func aRenewalWhoseConnectionIsClosedTellsNothingMore() async throws {
        let server = try await StubServer { _ in .signedIn("B") }
        let keeper = TestKeeper(onStart: { await $0.close() })
        let connection = try Connection.sample(server, session: .sample(isExpired: true), keeper: keeper)

        await #expect(throws: CancellationError.self) { try await connection.api(Things.list) }

        #expect(keeper.events == [.starts])
        #expect(server.requests.isEmpty)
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
        #expect(try server.sent(0)["Cookie"] == "backoffice_refresh_token=refresh-old")
        #expect(try server.sent(1)["Authorization"] == "Bearer new")
        #expect(try server.sent(2)["Cookie"] == "backoffice_refresh_token=refresh-new")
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
        #expect(try server.sent(0)["Cookie"] == nil)
    }
}
