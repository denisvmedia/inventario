import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct SignedLinkTests {
    private let folder: Folder

    init() throws { folder = try Folder() }

    /// Refuses the links that have expired and gives out new ones.
    private func renewing() async throws -> StubServer {
        try await StubServer { request in
            if request.target.hasSuffix("sig=expired") { return .status(401) }
            if request.target.contains("/files/download/") { return .picture() }
            return .json(Links.answer("photo"))
        }
    }

    @Test
    func anExpiredCoverRenewsTheLinkAndNotTheSession() async throws {
        let (server, keeper) = (try await renewing(), TestKeeper())
        let cache = try FileCache.sample(server, in: folder.url, keeper: keeper)

        #expect(try await cache.picture(of: .sample(signature: "expired"), .row) != nil)

        #expect(server.targets == [
            "GET \(Links.thumbnail("photo", signature: "expired"))", "GET /api/v1/g/home/files/photo",
            "GET \(Links.thumbnail("photo"))"
        ])
        #expect(server.requests.map { $0["Authorization"] } == [nil, "Bearer access-A", nil])
        #expect(server.requests.map { $0["Cookie"] } == Array(repeating: "refresh_token=refresh-A", count: 3))
        #expect(keeper.events.isEmpty)
    }

    @Test
    func anExpiredOriginalRenewsTheLinkAndNotTheSession() async throws {
        let (server, keeper) = (try await renewing(), TestKeeper())
        let cache = try FileCache.sample(server, in: folder.url, keeper: keeper)

        let file = try await cache.original(of: .sample(signature: "expired"))

        #expect(try Data(contentsOf: file) == Picture.jpeg())
        #expect(server.targets == [
            "GET \(Links.original("photo", signature: "expired"))", "GET /api/v1/g/home/files/photo",
            "GET \(Links.original("photo"))"
        ])
        #expect(server.requests.map { $0["Authorization"] } == [nil, "Bearer access-A", nil])
        #expect(keeper.events.isEmpty)
    }

    /// The access token is over, too. The question for the link renews it, and the new link is for the new session.
    @Test
    func anExpiredLinkWorksAfterALongBreak() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            if request.target.hasSuffix("sig=expired") { return .status(401) }
            return request.target.contains("/files/download/") ? .picture() : .json(Links.answer("photo"))
        }
        let keeper = TestKeeper()
        let cache = try FileCache.sample(server, in: folder.url, session: .sample(isExpired: true), keeper: keeper)

        #expect(try await cache.picture(of: .sample(signature: "expired"), .row) != nil)

        #expect(server.targets.map { $0.split(separator: "/").last } == [
            "small?sig=expired", "refresh", "photo", "small?sig=fresh"
        ])
        #expect(try server.sent(3)["Cookie"] == "refresh_token=refresh-B")
        #expect(keeper.events.count == 2)
    }

    /// A link that is still good needs no fresh access token.
    @Test
    func aGoodLinkRenewsNothing() async throws {
        let (server, keeper) = (try await renewing(), TestKeeper())
        let cache = try FileCache.sample(server, in: folder.url, session: .sample(isExpired: true), keeper: keeper)

        #expect(try await cache.picture(of: .sample(), .row) != nil)

        #expect(server.requests.count == 1)
        #expect(keeper.events.isEmpty)
    }

    /// Another call renews the session after the question for the link has left.
    @Test
    func aLinkIsUsedWithTheSessionThatAskedForIt() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("refresh") { return .signedIn("B") }
            if request.target.hasSuffix("things") {
                return request["Authorization"] == "Bearer access-B" ? .json("{}") : .status(401)
            }
            if request.target.contains("/files/download/") {
                return request["Cookie"] == "refresh_token=refresh-A" ? .picture() : .status(401)
            }
            await held.wait()
            return .json(Links.answer("photo"))
        }
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)
        let unknown = ItemCover(fileID: "photo", thumbnails: nil)
        let loading = Task { try await cache.picture(of: unknown, .row) }
        try await server.request(0)

        _ = try await connection.api(Things.list)
        held.open()

        #expect(try await loading.limitedValue != nil)
    }

    @Test
    func aLinkThatIsRefusedAgainIsNotAskedForForever() async throws {
        let server = try await StubServer { request in
            request.target.contains("/files/download/") ? .status(401) : .json(Links.answer("photo"))
        }
        let cache = try FileCache.sample(server, in: folder.url)

        // The text of `credentials` would tell a person that the password is wrong.
        await #expect(throws: Failure.unexpected) { try await cache.original(of: .sample()) }

        #expect(server.requests.count == 3)
        #expect(try folder.names.isEmpty)
    }

    /// The session of one account ends, and another account signs in before the server refuses the link.
    @Test
    func aLinkIsNotRenewedForAnotherSignIn() async throws {
        let held = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("login") { return .signedIn("B") }
            if request.target.contains("/files/download/") { await held.wait() }
            return .status(401)
        }
        let connection = try Connection.sample(server)
        let cache = FileCache(in: folder.url, for: "home", from: connection)
        let late = Task { try await cache.picture(of: .sample(), .row) }
        try await server.request(0)
        await #expect(throws: Failure.expired) { try await connection.api(Things.list) }
        _ = try await connection.login(email: "other@example.org", password: Secret("password"))

        held.open()

        await #expect(throws: Failure.expired) { try await late.limitedValue }
        #expect(!server.targets.contains { $0.hasSuffix("/files/photo") })
    }

    /// An operator who acts as a user has no refresh token. The links are then bound to nothing.
    @Test
    func aSessionWithoutARefreshTokenSendsNoCookie() async throws {
        let server = try await renewing()
        let session = Session(
            account: .sample, access: Secret("access"), refresh: nil, csrf: nil,
            expiresAt: Date(timeIntervalSinceNow: 900)
        )
        let cache = try FileCache.sample(server, in: folder.url, session: session)

        #expect(try await cache.picture(of: .sample(signature: "expired"), .row) != nil)

        #expect(server.requests.map { $0["Cookie"] } == [nil, nil, nil])
        #expect(server.requests.map { $0["Authorization"] } == [nil, "Bearer access", nil])
    }

    @Test
    func aCoverComesFromNoOtherAddress() async throws {
        let (server, other) = (try await StubServer(), try await StubServer())
        let cache = try FileCache.sample(server, in: folder.url)

        for address in [
            other.address + Links.thumbnail("photo"), Links.original("photo"), "/api/v1/files/download/photo",
            "/api/v1/g/home/files/photo", Links.thumbnail("photo") + "#part", "//example.org" + Links.thumbnail("photo")
        ] {
            let cover = ItemCover(
                fileID: "photo", thumbnails: Thumbnails(small: address, medium: nil, large: nil)
            )
            await #expect(throws: Failure.unexpected, "\(address)") { try await cache.picture(of: cover, .row) }
        }

        #expect(server.requests.isEmpty)
        #expect(other.requests.isEmpty)
    }

    @Test(arguments: ["../photo", "a/b", "", ".", "photo-ž", String(repeating: "a", count: 300)])
    func anIdThatIsNoFileNameIsRefused(id: String) async throws {
        let server = try await StubServer()
        let cache = try FileCache.sample(server, in: folder.url)
        let cover = ItemCover(fileID: id, thumbnails: ItemCover.sample().thumbnails)

        await #expect(throws: Failure.unexpected) { try await cache.picture(of: cover, .row) }

        #expect(server.requests.isEmpty)
    }
}
