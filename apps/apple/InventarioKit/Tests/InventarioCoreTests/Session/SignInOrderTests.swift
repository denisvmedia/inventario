import Foundation
import Testing

@testable import InventarioCore

/// A sign-in on a connection that has a session already, for example after a change of the password. The server has
/// ended the old session then, and a renewal with its token would end the new one, too.
@Suite(.timeLimit(.minutes(5)))
struct SignInOrderTests {
    private func login(_ connection: Connection) async throws -> SignInResult {
        try await connection.login(email: "person@example.org", password: Secret("password"))
    }

    @Test(arguments: [Reply.signedIn("B"), .status(401), .hangUp])
    func aSignInWaitsForARenewalThatIsUnderWay(renewal: Reply) async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") { return .signedIn("C") }
            guard request.target.hasSuffix("refresh") else { return .json("{}") }
            await held.wait()
            return renewal
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, session: .sample(isExpired: true), store: store)
        let connection = try await connections.connection
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)

        let signIn = Task { try await login(connection) }
        try await connection.turn.hasLine(longerThan: 0)
        #expect(server.targets == ["POST /api/v1/auth/refresh"])
        held.open()

        #expect(try await signIn.limitedValue == .signedIn(.sample))
        _ = try? await reading.limitedValue
        #expect(store.read()?.session?.refresh == Secret("refresh-C"))
        #expect(await connections.active?.account == .sample)
        _ = try await connection.api(Things.create)
        #expect(server.requests.last?["Authorization"] == "Bearer access-C")
    }

    @Test
    func aRenewalThatWaitsForASignInIsNotSent() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard request.target.hasSuffix("login") else {
                return request["Authorization"] == "Bearer access-C" ? .json("{}") : .status(401)
            }
            await held.wait()
            return .signedIn("C")
        }
        let store = TestStore()
        let connections = try await Connections.sample(server, store: store)
        let connection = try await connections.connection
        let signIn = Task { try await login(connection) }
        try await server.request(0)

        let late = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 0)
        held.open()

        #expect(try await signIn.limitedValue == .signedIn(.sample))
        await #expect(throws: Failure.expired) { try await late.limitedValue }
        _ = try await connection.api(Things.list)
        #expect(server.targets == ["POST /api/v1/auth/login", "GET /api/v1/things", "GET /api/v1/things"])
        #expect(store.read()?.session?.refresh == Secret("refresh-C"))
    }

    /// The renewal of the old session is still waiting when the new one needs a renewal, too.
    @Test
    func aNewSessionGetsARenewalOfItsOwn() async throws {
        let (answered, stored) = (Latch(), Latch())
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("D") }
            guard request.target.hasSuffix("login") else {
                return request["Authorization"] == "Bearer access-D" ? .json("{}") : .status(401)
            }
            await answered.wait()
            return .signedIn("C")
        }
        let keeper = TestKeeper(onChange: { await stored.wait() })
        let connection = try Connection.sample(server, keeper: keeper)
        let signIn = Task { try await login(connection) }
        try await server.request(0)
        let late = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 0)
        answered.open()
        try await keeper.hears()
        let reading = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 1)

        stored.open()

        _ = try await signIn.limitedValue
        await #expect(throws: Failure.expired) { try await late.limitedValue }
        _ = try await reading.limitedValue
        #expect(server.targets.count { $0.hasSuffix("refresh") } == 1)
    }

    /// The end of the old renewal is not the end of the new one.
    @Test
    func theRenewalOfANewSessionServesLaterCalls() async throws {
        let (answered, stored, renewed) = (Latch(), Latch(), Latch())
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") {
                await renewed.wait()
                return .signedIn("D")
            }
            guard request.target.hasSuffix("login") else {
                return request["Authorization"] == "Bearer access-D" ? .json("{}") : .status(401)
            }
            await answered.wait()
            // This session has to be renewed before its first call.
            return .signedIn("C", lifetime: 1)
        }
        let keeper = TestKeeper(onChange: { await stored.wait() })
        let connection = try Connection.sample(server, keeper: keeper)
        let signIn = Task { try await login(connection) }
        try await server.request(0)
        let late = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 0)
        answered.open()
        try await keeper.hears()
        let first = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 1)
        stored.open()
        _ = try await signIn.limitedValue
        await #expect(throws: Failure.expired) { try await late.limitedValue }
        try await server.request(2)

        let second = Task.immediate { try await connection.api(Things.list) }
        // The connection takes this after the call, which has joined a renewal by then.
        await connection.cancelSignOut()
        renewed.open()

        _ = try await first.limitedValue
        _ = try await second.limitedValue
        #expect(server.targets.count { $0.hasSuffix("refresh") } == 1)
    }

    @Test
    func aRenewalGoesOnAfterASignInThatIsRefused() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            guard request.target.hasSuffix("login") else { return .json("{}") }
            await held.wait()
            return .status(401)
        }
        let connection = try Connection.sample(server, session: .sample(isExpired: true))
        let signIn = Task { try await login(connection) }
        try await server.request(0)
        let reading = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 0)

        held.open()

        await #expect(throws: Failure.credentials) { try await signIn.limitedValue }
        _ = try await reading.limitedValue
        #expect(try server.sent(1)["Cookie"] == "refresh_token=refresh-A")
        #expect(try server.sent(2)["Authorization"] == "Bearer access-B")
    }

    /// Nothing may be sent for a session that ends in this moment.
    @Test
    func aSignInThatHasWaitedForTooLongIsNotSent() async throws {
        let held = Latch()
        let server = try await StubServer.renewing(held)
        let connection = try Connection.sample(server, session: .sample(isExpired: true))
        let reading = Task { try await connection.api(Things.list) }
        try await server.request(0)
        let signIn = Task { try await login(connection) }
        try await connection.turn.hasLine(longerThan: 0)

        await connection.beginSignOut()
        held.open()

        await #expect(throws: CancellationError.self) { try await signIn.limitedValue }
        await #expect(throws: CancellationError.self) { try await reading.limitedValue }
        #expect(server.targets == ["POST /api/v1/auth/refresh"])
    }

    /// Its caller has nothing to say about a connection that is gone, and an expired session would be news.
    @Test
    func aRenewalThatWaitsWhileTheConnectionClosesIsCanceled() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .silence : .status(401) }
        let connection = try Connection.sample(server)
        let signIn = Task { try await login(connection) }
        try await server.request(0)
        let reading = Task { try await connection.api(Things.list) }
        try await connection.turn.hasLine(longerThan: 0)

        await connection.close()

        await #expect(throws: CancellationError.self) { try await signIn.limitedValue }
        await #expect(throws: CancellationError.self) { try await reading.limitedValue }
        #expect(server.targets.count { $0.hasSuffix("refresh") } == 0)
    }

    @Test
    func aSignInThatIsAnsweredAfterTheEndDoesNotCount() async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .signedIn("A")
        }
        let keeper = TestKeeper()
        let connection = try Connection.sample(server, session: nil, keeper: keeper)
        let signIn = Task { try await login(connection) }
        try await server.request(0)

        await connection.beginSignOut()
        held.open()

        await #expect(throws: CancellationError.self) { try await signIn.limitedValue }
        #expect(keeper.events.isEmpty)
        await connection.cancelSignOut()
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
    }

    @Test
    func aCanceledSignInLeavesItsPlace() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .silence : .signedIn("B") }
        let connection = try Connection.sample(server, session: .sample(isExpired: true))
        let signIn = Task { try await login(connection) }
        try await server.request(0)

        signIn.cancel()

        await #expect(throws: CancellationError.self) { try await signIn.limitedValue }
        _ = try await connection.api(Things.list)
    }

    // MARK: Calls of an earlier sign-in

    /// The person may be the same one. But the call belongs to what was on the screen before.
    @Test(arguments: ["user", "other"])
    func aCallIsNotRepeatedAfterAnotherSignIn(account: String) async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") {
                return .json(
                    #"{"access_token": "new", "csrf_token": "c", "expires_in": 900, "user": {"id": "\#(account)"}}"#,
                    headers: ["Set-Cookie: refresh_token=new"]
                )
            }
            if request.method == "POST", request.target.hasSuffix("things") { await held.wait() }
            return .status(401)
        }
        let connection = try Connection.sample(server)
        let late = Task { try await connection.api(Things.create) }
        try await server.request(0)
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        _ = try await login(connection)

        held.open()

        await #expect(throws: Failure.expired) { try await late.limitedValue }
        #expect(server.targets.count { $0 == "POST /api/v1/things" } == 1)
        #expect(server.targets.count { $0.hasSuffix("refresh") } == 1)
    }

    /// Reading the file goes on until this test has closed its end of the pipe.
    @Test
    func anUploadIsNotSentAfterAnotherSignIn() async throws {
        let server = try await StubServer { $0.target.hasSuffix("login") ? .signedIn("B") : .json("{}") }
        let folder = try Folder()
        let pipe = folder.file("pipe").path()
        try #require(mkfifo(pipe, 0o600) == 0)
        let connection = try Connection.sample(server)
        let file = UploadFile(folder.file("pipe"), name: "photo", mimeType: "image/jpeg")
        let upload = Task { try await connection.upload([file], with: Things.create) }
        // This works as soon as somebody reads.
        var output = open(pipe, O_WRONLY | O_NONBLOCK)
        while output < 0 {
            try Task.checkCancellation()
            await Task.yield()
            output = open(pipe, O_WRONLY | O_NONBLOCK)
        }

        _ = try await login(connection)
        close(output)

        await #expect(throws: Failure.expired) { try await upload.limitedValue }
        #expect(server.targets == ["POST /api/v1/auth/login"])
    }
}
