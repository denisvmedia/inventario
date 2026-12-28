import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct SupportSessionsTests {
    private static let start = "POST /api/v1/admin/users/guest/impersonate"
    private static let end = "POST /api/v1/admin/impersonation/end"
    private static let logout = "POST /api/v1/backoffice/auth/logout"
    private static let answer = Reply.json("""
        {"user":{"id":"guest","name":"Guest"},"access_token":"guest-only","csrf_token":"proof","expires_in":10}
        """)

    private func office(_ server: StubServer, clock: TestClock = TestClock()) async throws -> Connections {
        let saved = try SavedConnection(server, session: .sample())
        let office = Connections(plane: .operator, client: .sample, store: MemorySessionStore(saved), clock: clock)
        try await office.restore()
        return office
    }

    private func start(_ office: Connections) async throws -> Borrowed {
        try await office.act(as: "guest", on: office.connection)
    }

    @Test(arguments: [
        ("admin.impersonate.target_is_admin", Failure.operatorAccount),
        ("admin.impersonate.target_blocked", Failure.userBlocked),
        ("tenant.not_active", Failure.tenantStopped)
    ])
    func refusalsLeaveTheOperatorSignedIn(code: String, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(422, #"{"errors":[{"code":"\#(code)"}]}"#) }
        let office = try await office(server)
        await #expect(throws: failure) { try await start(office) }
        #expect(await office.active?.account == .sample)
        #expect(server.targets == [Self.start])
    }

    @Test
    func aBorrowedSessionEndsWithoutBeingRenewed() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .status(401)
        }
        let office = try await office(server)
        let session = try await start(office)
        let connection = session.active.connection
        #expect(session.active.isBorrowed)
        #expect(connection.plane == .inventory)
        #expect(try await connection.current().session.refresh == nil)
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        #expect(server.requests.count == 2)
        #expect(try server.sent(1)["Authorization"] == "Bearer guest-only")
        #expect(try server.sent(1)["Cookie"] == nil)
        #expect(await session.connections.active?.hasEnded == true)
        #expect(await office.active?.account == .sample)
        await office.endActing(session)
    }

    @Test
    func endingABorrowedSessionKeepsTheOperatorSignedIn() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .status(204)
        }
        let office = try await office(server)
        let session = try await start(office)
        let active = try #require(await office.active)
        #expect(active.scope != session.active.scope)
        #expect(session.account.id == "guest")
        await office.endActing(session)
        #expect(await office.active == active)
        #expect(await session.connections.active?.account == nil)
        #expect(server.targets == [Self.start, Self.end])
        #expect(try server.sent(0)["Authorization"] == "Bearer access-A")
        #expect(try server.sent(1)["Authorization"] == "Bearer guest-only")
        #expect(try server.sent(1)["X-CSRF-Token"] == "proof")
        #expect(try server.sent(1)["Cookie"] == nil)
    }

    @Test
    func signingOutEndsBothSessions() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .status(204)
        }
        let office = try await office(server)
        let session = try await start(office)
        try await office.signOutFromOutside()
        #expect(server.targets == [Self.start, Self.end, Self.logout])
        #expect(await office.active?.account == nil)
        #expect(await session.connections.active?.account == nil)
    }

    @Test
    func signingOutAlsoEndsASessionThatIsStillOpening() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            guard request.target.hasSuffix("impersonate") else { return .status(204) }
            await held.wait()
            return Self.answer
        }
        let office = try await office(server)
        let active = try #require(await office.active)
        let opening = Task { try await start(office) }
        try await server.request(0)
        let ending = Task { try await office.signOut(of: active) }
        while await active.connection.isOpen {
            try Task.checkCancellation()
            await Task.yield()
        }
        held.open()
        await #expect(throws: CancellationError.self) { try await opening.limitedValue }
        try await ending.limitedValue
        #expect(server.targets == [Self.start, Self.end, Self.logout])
        #expect(await office.active?.account == nil)
    }

    @Test
    func anAnswerFromSomethingElseDoesNotKeepTheBorrowedSessionOpen() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .status(200, "<html>Sign in</html>")
        }
        let office = try await office(server)
        let session = try await start(office)
        await office.endActing(session)
        #expect(await session.connections.active?.account == nil)
        #expect(await session.active.connection.isOpen == false)
        #expect(server.targets == [Self.start, Self.end])
    }

    @Test
    func expirationAndTheLimitForEndingUseTheClock() async throws {
        let clock = TestClock()
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .silence
        }
        let office = try await office(server, clock: clock)
        let session = try await start(office)
        try await clock.hasSleeper(for: .seconds(10))
        clock.advance(by: .seconds(10))
        try await server.request(1)
        try await clock.hasSleeper(for: .seconds(2.5))
        clock.advance(by: .seconds(2.5))
        try await Task { await office.endActing(session) }.limitedValue
        #expect(await session.connections.active?.hasEnded == true)
        #expect(server.targets == [Self.start, Self.end])
    }

    @Test
    func endingDeletesOnlyTheTemporaryAccountAndItsQueue() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("impersonate") ? Self.answer : .status(204)
        }
        let office = try await office(server)
        let session = try await start(office)
        let owner = DataOwner(scope: session.active.scope, account: session.account.id)
        let folders = session.active.folders
        #expect(folders !== AccountFolders.ofThisApp)
        let file = try folders.folder("files", of: owner, in: .cache).appending(path: "photo")
        try Data("photo".utf8).write(to: file)
        let source = StagedFile(file, title: "Bike.jpg", mimeType: "image/jpeg", isDocument: false)
        let pending = await session.queue.add([source], to: .to("bike", of: owner))
        try Data("cached photo".utf8).write(to: file)
        #expect(pending.isEmpty)
        #expect(await office.unsentWhileActing() == 1)
        await office.endActing(session)
        #expect(!FileManager.default.fileExists(atPath: file.path()))
        #expect(try folders.existing("uploads", in: .lasting).isEmpty)
        #expect(await session.queue.uploads.isEmpty)
        #expect(session.filesNotSent == 1)
        #expect(throws: Failure.storage) { try folders.folder("camera", of: owner, in: .lasting) }
        let next = try await start(office)
        #expect(next.active.scope != session.active.scope)
        #expect(next.filesNotSent == 0)
        #expect(await office.unsentWhileActing() == 0)
        await office.endActing(next)
    }
}
