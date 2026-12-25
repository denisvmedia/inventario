import Foundation
import Testing

@testable import InventarioCore

/// A request waits for a place, for a thumbnail or for an answer. Meanwhile the account signs out, or another one signs
/// in on the same connection.
@Suite(.timeLimit(.minutes(5)))
struct LateRequestTests {
    private let folder: Folder

    init() throws { folder = try Folder() }

    private func server(_ answer: @escaping StubServer.Handler) async throws -> StubServer {
        try await StubServer { $0.target.hasSuffix("login") ? .signedIn("B") : await answer($0) }
    }

    private func signInAsAnother(on connection: Connection) async throws {
        _ = try await connection.login(email: "other@example.org", password: Secret("password"))
    }

    /// Asks for a picture and an original, does `work` while both wait for a place, and then lets them go on.
    private func requests(
        to cache: FileCache, during work: () async throws -> Void
    ) async throws -> [Task<Void, any Error>] {
        for _ in 1...4 { #expect(await cache.downloads.enterNow()) }
        let requests = [
            Task { _ = try await cache.picture(of: .sample(), .row) },
            Task { _ = try await cache.original(of: .sample()) }
        ]
        try await cache.downloads.hasLine(longerThan: 1)
        try await work()
        for _ in 1...4 { await cache.downloads.leave() }
        return requests
    }

    @Test
    func aRequestThatWaitsForAPlaceIsNotForTheNextSignIn() async throws {
        let server = try await server { _ in .picture() }
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)

        let late = try await requests(to: cache) { try await signInAsAnother(on: connection) }

        for request in late { await #expect(throws: Failure.expired) { try await request.limitedValue } }
        #expect(server.requests.count == 1)
        #expect(try folder.names.isEmpty)
    }

    /// Both ask for the same files. The new request does not get the error of the old one.
    @Test
    func aRequestAfterTheNextSignInDoesNotWaitForAnOldOne() async throws {
        let server = try await server { _ in .picture() }
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)
        var new: [Task<Void, any Error>] = []

        let late = try await requests(to: cache) {
            try await signInAsAnother(on: connection)
            new = [
                Task { _ = try await cache.picture(of: .sample(), .row) },
                Task { _ = try await cache.original(of: .sample()) }
            ]
            try await cache.downloads.hasLine(longerThan: 3)
        }

        for request in late { await #expect(throws: Failure.expired) { try await request.limitedValue } }
        for request in new { try await request.limitedValue }
        #expect(try folder.names == ["photo-original", "photo-row"])
    }

    @Test
    func aRequestThatWaitsForAThumbnailIsNotForTheNextSignIn() async throws {
        let server = try await server { _ in .placeholder }
        let (connection, clock) = (try Connection.sample(server), TestClock())
        let cache = FileCache(in: folder.url, for: "home", from: connection, memory: 1 << 20, clock: clock)
        let late = Task { try await cache.picture(of: .sample(), .row) }
        try await clock.hasSleeper(for: .milliseconds(600))

        try await signInAsAnother(on: connection)
        clock.advance(by: .milliseconds(600))

        await #expect(throws: Failure.expired) { try await late.limitedValue }
        #expect(server.requests.count == 2)
    }

    /// The new link would be for the session of the account before.
    @Test
    func aNewLinkIsNotUsedAfterTheNextSignIn() async throws {
        let held = Latch()
        let server = try await server { request in
            if request.target.hasSuffix("sig=expired") { return .status(401) }
            if request.target.contains("/files/download/") { return .picture() }
            await held.wait()
            return .json(Links.answer("photo"))
        }
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)
        let late = Task { try await cache.picture(of: .sample(signature: "expired"), .row) }
        try await server.request(1)

        try await signInAsAnother(on: connection)
        held.open()

        await #expect(throws: Failure.expired) { try await late.limitedValue }
        #expect(server.requests.count == 3)
        #expect(try folder.names.isEmpty)
    }

    /// The data of an account is deleted after its sign-out.
    @Test
    func noRequestBringsTheFolderBackAfterTheSignOut() async throws {
        let server = try await server { _ in .picture() }
        let connection = try Connection.sample(server)
        let media = folder.file("account")
        let cache = FileCache(in: media, for: "home", from: connection)

        let late = try await requests(to: cache) { await connection.close() }
        let later = [
            Task { _ = try await cache.picture(of: .sample(), .tile) },
            Task { _ = try await cache.original(of: .sample("other")) }
        ]

        for request in late + later {
            await #expect(throws: CancellationError.self) { try await request.limitedValue }
        }
        #expect(server.requests.isEmpty)
        #expect(try folder.names.isEmpty)
    }

    @Test
    func whatIsOnTheDeviceNeedsNoSession() async throws {
        let cache = try await FileCache.sample(server { _ in .picture() }, in: folder.url, session: nil)
        for name in ["photo-row", "photo-original"] { try Picture.jpeg().write(to: folder.file(name)) }

        #expect(try await cache.picture(of: .sample(), .row) != nil)
        #expect(try await cache.original(of: .sample()) == folder.file("photo-original"))
        await #expect(throws: Failure.expired) { try await cache.picture(of: .sample("other"), .row) }
    }
}
