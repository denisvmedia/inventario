import Foundation
import Testing

@testable import InventarioCore

/// Whose session sends the files, and what happens to them when somebody else signs in.
@Suite(.timeLimit(.minutes(5)))
struct UploadSignInTests {
    private let asker = Asker()

    /// Two files of the person wait, and the session is over. `asker` is asked when somebody would lose files.
    private func waiting() async throws -> (bench: UploadBench, queue: UploadQueue) {
        let bench = try await UploadBench(session: nil)
        let queue = bench.open()
        _ = await queue.send(try bench.photo(), try bench.photo())
        await bench.connections.askBeforeSignIn { [asker] owner in
            await queue.lost(to: owner) == 0 ? true : await asker.ask(owner)
        }
        return (bench, queue)
    }

    private func login(_ bench: UploadBench) async throws -> SignInResult {
        try await bench.connections.connection.login(email: "person@example.org", password: Secret("password"))
    }

    private let other = DataOwner(scope: "scope", account: "other")

    @Test
    func anotherAccountSignsInOnlyAfterTheLossOfFilesIsAccepted() async throws {
        let (bench, queue) = try await waiting()
        bench.answer(.signedInAsOther(), .json("{}"))
        let declined = Task { try await login(bench) }
        try await asker.isAsked()
        #expect(asker.state.value.questions == [other])
        #expect(await bench.connections.active?.account == nil, "Nobody is signed in before the answer")
        asker.answer(false)

        #expect(try await declined.limitedValue == .declined)
        #expect(await bench.connections.active?.account == nil)
        #expect(bench.store.read()?.session == nil)
        #expect(await queue.uploads.count == 2)
        let end = try await bench.server.request(1)
        #expect(end.target == "/api/v1/auth/logout")
        #expect(end["Authorization"] == "Bearer access-other")

        bench.answer(.signedInAsOther())
        asker.answer(true)
        #expect(try await login(bench) != .declined)
        #expect(await bench.connections.active?.account?.id == "other")
        #expect(bench.server.requests.count == 3, "The new session has ended on the server")
    }

    @Test
    func theAccountOfTheWaitingFilesSignsInWithoutAQuestion() async throws {
        let (bench, queue) = try await waiting()
        bench.answer(.signedIn("B"))

        #expect(try await login(bench) == .signedIn(.sample))

        #expect(asker.state.value.questions.isEmpty)
        bench.answer(.uploaded("1"), .json("{}"), .uploaded("2"), .json("{}"))
        await queue.resumeAll()
        #expect(await queue.uploads.isEmpty)
        #expect(try bench.server.sent(1)["Authorization"] == "Bearer access-B")
    }

    @Test
    func aSignInThatIsCanceledLeavesNoQuestionAndNoSession() async throws {
        let (bench, queue) = try await waiting()
        bench.answer(.signedInAsOther(), .json("{}"))
        let signIn = Task { try await login(bench) }
        try await asker.isAsked()

        signIn.cancel()

        try await asker.state.first { $0.canceled == 1 }
        #expect(try await signIn.limitedValue == .declined)
        #expect(try await bench.server.request(1).target == "/api/v1/auth/logout")
        #expect(await bench.connections.active?.account == nil)
        #expect(await queue.uploads.count == 2)
    }

    @Test
    func aServerChangeEndsTheQuestionAndTheNewSession() async throws {
        let (bench, _) = try await waiting()
        bench.answer(.signedInAsOther(), .json("{}"))
        let signIn = Task { try await login(bench) }
        try await asker.isAsked()

        try await bench.connections.select(try Endpoint(bench.server.address + "/other"))

        #expect(asker.state.value.canceled == 1)
        #expect(try await signIn.limitedValue == .declined)
        // The change has waited until the server knew that the session is over.
        let end = try bench.server.sent(1)
        #expect(end.target == "/api/v1/auth/logout")
        #expect(end["Authorization"] == "Bearer access-other")
    }

    /// The session ends while a file is on its way, and somebody else signs in on the same connection before the next
    /// step.
    @Test
    func anUploadGoesOnOnlyInTheSignInItStartedWith() async throws {
        let folder = try Folder()
        let held = Latch()
        let account = Watched("other")
        let server = try await StubServer { request in
            switch request.target {
            case "/api/v1/auth/login": return account.value == "other" ? .signedInAsOther() : .signedIn("B")
            case "/api/v1/auth/refresh", "/api/v1/things": return .status(401)
            case "/api/v1/g/home/uploads/file":
                await held.wait()
                return .uploaded()
            default: return .json("{}")
            }
        }
        let connections = try await Connections.sample(server)
        let connection = try await connections.connection
        let queue = UploadQueue(connections, folders: folder.accounts, clock: TestClock())
        try Data("picture".utf8).write(to: folder.file("photo"))
        let photo = StagedFile(folder.file("photo"), title: "a", mimeType: "image/jpeg", isDocument: false)
        _ = await queue.add([photo], to: .item)
        try await server.request(0)

        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        _ = try await connection.login(email: "other@example.org", password: Secret("password"))
        held.open()
        await queue.settled()

        #expect(await queue.failures == [.expired])
        #expect(!server.requests.contains { $0["Authorization"] == "Bearer access-other" })
        await queue.resumeAll()
        #expect(!server.requests.contains { $0["Authorization"] == "Bearer access-other" }, "The file waits")

        // The server has the file already, so its owner only attaches it.
        account.change { $0 = "user" }
        _ = try await connection.login(email: "person@example.org", password: Secret("password"))
        let before = server.requests.count
        await queue.resumeAll()
        #expect(server.targets.dropFirst(before) == ["POST /api/v1/g/home/files/file-1/links"])
        #expect(await queue.uploads.isEmpty)
    }

    /// Another server can have an inventory and an item with the same names.
    @Test
    func anotherServerGetsNothing() async throws {
        let bench = try await UploadBench(.silence)
        let other = try await StubServer { $0.target.hasSuffix("login") ? .signedIn("C") : .json("{}") }
        let queue = bench.open()
        _ = await queue.add([try bench.photo()], to: .item)
        try await bench.server.request(0)

        try await bench.connections.select(try Endpoint(other.address))
        await queue.settled()
        #expect(await queue.failures == [nil], "A closed connection is no failure")

        _ = try await bench.connections.connection.login(email: "person@example.org", password: Secret("password"))
        await queue.resumeAll()
        #expect(other.targets == ["POST /api/v1/auth/login"])

        let owner = try #require(await bench.connections.active?.owner)
        #expect(await queue.keepOnly([.account(owner)]) == 1)
        #expect(try bench.stored.isEmpty)
    }

    @Test
    func filesOfAnotherAccountAreRemoved() async throws {
        let bench = try await UploadBench()
        await bench.server.stop()
        let queue = bench.open()
        _ = await queue.send(try bench.photo())
        _ = await queue.send(try bench.photo(), to: .to("item-1", of: other))

        #expect(await queue.lost(to: UploadBench.owner) == 1)
        #expect(await queue.keepOnly([.scope("scope")]) == 0, "A session that has ended deletes nothing")
        #expect(await queue.keepOnly([.account(UploadBench.owner)]) == 1)

        #expect(await queue.uploads.map(\.target) == [.item])
        #expect(try bench.stored.count == 2)
    }

    /// A sign-out deletes what the question has promised to delete, also what is on its way at that moment.
    @Test
    func aFileOnItsWayStopsWhenItsAccountGoes() async throws {
        let bench = try await UploadBench(.silence)
        let queue = bench.open()
        _ = await queue.add([try bench.photo()], to: .item)
        try await bench.server.request(0)

        #expect(await queue.keepOnly([.scope("next")]) == 1)
        let wait = await ContinuousClock().measure { await queue.settled() }
        #expect(wait < .seconds(20), "The request goes on until nobody answers")

        #expect(bench.server.requests.count == 1)
        #expect(try bench.stored.isEmpty)
    }
}

/// The question of an app whose person answers when the test says so.
private final class Asker: Sendable {
    struct State {
        var questions: [DataOwner] = []
        var answers: [Bool] = []
        var canceled = 0
    }

    let state = Watched(State())

    func ask(_ owner: DataOwner) async -> Bool {
        let number = state.change { state in
            state.questions.append(owner)
            return state.questions.count
        }
        do {
            return try await state.first { $0.answers.count >= number }.answers[number - 1]
        } catch {
            state.change { $0.canceled += 1 }
            return false
        }
    }

    func isAsked() async throws { try await state.first { !$0.questions.isEmpty } }
    func answer(_ isYes: Bool) { state.change { $0.answers.append(isYes) } }
}

extension Reply {
    fileprivate static func signedInAsOther() -> Reply {
        .json(
            """
            {"access_token": "access-other", "csrf_token": "csrf-other", "expires_in": 900, "token_type": "Bearer",
             "user": {"id": "other", "name": "Other", "email": "other@example.org"}}
            """,
            headers: ["Set-Cookie: refresh_token=refresh-other; Path=/api/v1; HttpOnly"]
        )
    }
}
