import CryptoKit
import Foundation
import Testing

@testable import InventarioCore

/// A browser that a test drives. A page stays open until the test ends the visit.
final class TestWebSession: WebSession {
    struct Visit: Sendable {
        let page: URL
        let scheme: String

        subscript(name: String) -> String? {
            URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
        }

        /// The address on the page of the server with which the browser comes back.
        func address(_ rest: String) -> String { "\(scheme):/oauth2redirect?state=\(self["state"] ?? "")&\(rest)" }
    }

    private let visits = Watched<[Visit]>([])
    private let answer: @Sendable (Visit) async throws -> String

    init(_ answer: @escaping @Sendable (Visit) async throws -> String) {
        self.answer = answer
    }

    /// The first page, as soon as it is open.
    var visit: Visit {
        get async throws { try #require(try await visits.first { !$0.isEmpty }.first) }
    }

    func open(_ address: URL, until scheme: String) async throws -> URL {
        let visit = Visit(page: address, scheme: scheme)
        visits.change { $0.append(visit) }
        return try #require(URL(string: try await answer(visit)))
    }
}

@Suite(.timeLimit(.minutes(5)))
struct ProviderSignInTests {
    private let provider: SignInProvider

    init() throws {
        provider = try #require(SignInProvider(name: "oidc", label: "Sample ID"))
    }

    private func exchange(_ answer: Reply) async throws -> (Result<SignInResult, any Error>, StubServer) {
        let server = try await StubServer { _ in answer }
        let connection = try Connection.sample(server, session: nil)
        let grant = ProviderGrant(Secret("valid-grant"), verifier: Secret("verifier"))
        do {
            return (.success(try await connection.signIn(with: grant)), server)
        } catch {
            return (.failure(error), server)
        }
    }

    // MARK: The offer

    @Test
    func onlyKnownProvidersWithALabelAreOffered() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"can_link": true, "providers": [
                  {"name": "oidc", "display_name": "Sample ID"}, {"name": "github", "display_name": " "},
                  {"name": "other", "display_name": "Other"}, {"name": "google", "display_name": "Google"},
                  {"name": "oidc", "display_name": "Again"}, {"display_name": "Nameless"}]}
                """
            )
        }
        let providers = try await Connection.sample(server, session: nil).signInProviders()

        #expect(providers.map(\.label) == ["Sample ID", "Google"])
        #expect(server.targets == ["GET /api/v1/auth/oauth/mobile/providers"])
    }

    /// A proxy answers with 404 while the server behind it is down. A server from before the providers does the same.
    @Test(arguments: [(404, Failure.missing), (503, .server)])
    func aServerWithAProblemHasNotSaidThatItHasNone(status: Int, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(status) }
        await #expect(throws: failure) {
            try await Connection.sample(server, session: nil).signInProviders()
        }
    }

    // MARK: The visit

    @Test
    func theBrowserOpensThePageOfTheProvider() async throws {
        let server = try await StubServer()
        let web = TestWebSession { $0.address("grant=valid-grant") }
        let connection = try Connection.sample(server, prefix: "/home", session: nil)

        let grant = try await connection.authorize(with: provider, for: .signIn, in: web)

        let visit = try await web.visit
        let page = visit.page.absoluteString.split(separator: "?").first
        #expect(page == "\(server.address)/home/api/v1/auth/oauth/mobile/oidc/start")
        #expect(visit.scheme == "uk.vojt.denis.inventario")
        #expect(visit["purpose"] == nil)
        #expect(visit["client"] == nil)
        #expect(visit["return"] == "redirect")
        #expect(grant.value == Secret("valid-grant"))
        // The server compares the verifier with the challenge in this way.
        let hash = Data(SHA256.hash(data: Data(grant.verifier.value.utf8)))
        let challenge = try #require(visit["code_challenge"])
        #expect(Data(base64Encoded: challenge.replacing("-", with: "+").replacing("_", with: "/") + "=") == hash)
        for proof in [challenge, try #require(visit["state"]), grant.verifier.value] {
            #expect(proof.wholeMatch(of: /[A-Za-z0-9_-]{43}/) != nil)
        }
        #expect(server.requests.isEmpty)
    }

    @Test
    func eachVisitHasItsOwnProofs() throws {
        let attempts = try (0..<2).map { _ in try ProviderAttempt() }
        #expect(Set(attempts.flatMap { [$0.verifier.value, $0.state] }).count == 4)
    }

    @Test
    func connectingSaysWhatItIsFor() async throws {
        let web = TestWebSession { $0.address("grant=valid-grant") }
        let connection = try Connection.sample(try await StubServer())

        _ = try await connection.authorize(with: provider, for: .link, in: web)

        #expect(try await web.visit["purpose"] == "link")
        #expect(try await web.visit["return"] == "redirect")
    }

    @Test(arguments: [
        ("error=canceled", Failure.ssoCanceled), ("error=provider_unavailable", .ssoUnavailable),
        ("error=other", .ssoExpired), ("grant=not.valid", .ssoExpired),
        // The grant of another server.
        ("grant=h1-zJAFzFmt52ww1O8ndSUME7pjvBZDFTmljUKVE_9TWBAAQvK3pXw8Zc", .ssoExpired)
    ])
    func aVisitWithoutAGrantFails(rest: String, failure: Failure) async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server, session: nil)

        await #expect(throws: failure) {
            try await connection.authorize(with: provider, for: .signIn, in: TestWebSession { $0.address(rest) })
        }
        #expect(server.requests.isEmpty)
    }

    @Test
    func theGrantOfTheServerKeepsItsMark() async throws {
        let connection = try Connection.sample(try await StubServer(), session: nil)
        let grant = GrantMark.of(connection.endpoint) + "AQvK3pXw8Zc"

        let given = try await connection.authorize(
            with: provider, for: .signIn, in: TestWebSession { $0.address("grant=\(grant)") }
        )

        #expect(given.value == Secret(grant))
    }

    @Test
    func theWayBackFromAnotherVisitIsNotAccepted() async throws {
        let web = TestWebSession { "\($0.scheme):/oauth2redirect?state=\(String(repeating: "a", count: 43))&grant=x" }
        let connection = try Connection.sample(try await StubServer(), session: nil)

        await #expect(throws: Failure.ssoExpired) {
            try await connection.authorize(with: provider, for: .signIn, in: web)
        }
    }

    @Test
    func aClosedPageIsACancel() async throws {
        let connection = try Connection.sample(try await StubServer(), session: nil)
        await #expect(throws: Failure.ssoCanceled) {
            try await connection.authorize(
                with: provider, for: .signIn, in: TestWebSession { _ in throw Failure.ssoCanceled }
            )
        }
    }

    @Test(arguments: ["grant=valid-grant", "error=canceled"])
    func aVisitDoesNotOutliveItsServer(rest: String) async throws {
        let held = Latch()
        let server = try await StubServer()
        let connections = try await Connections.sample(server, session: nil)
        let connection = try await connections.connection
        let web = TestWebSession { visit in
            await held.wait()
            return visit.address(rest)
        }
        let visit = Task { try await connection.authorize(with: provider, for: .signIn, in: web) }
        _ = try await web.visit

        try await connections.select(try Endpoint("https://other.example"))
        held.open()

        await #expect(throws: CancellationError.self) { try await visit.limitedValue }
        #expect(server.requests.isEmpty)
    }

    @Test
    func aVisitDoesNotOutliveItsAccount() async throws {
        let held = Latch()
        let server = try await StubServer { _ in .signedIn("B") }
        let connection = try Connection.sample(server)
        let web = TestWebSession { visit in
            await held.wait()
            return visit.address("grant=valid-grant")
        }
        let visit = Task { try await connection.authorize(with: provider, for: .link, in: web) }
        _ = try await web.visit

        _ = try await connection.login(email: "b@example.org", password: Secret("password"))
        held.open()

        await #expect(throws: CancellationError.self) { try await visit.limitedValue }
    }

    // MARK: The exchange

    @Test
    func theGrantBringsASession() async throws {
        let (result, server) = try await exchange(.signedIn("A"))

        #expect(try result.get() == .signedIn(.sample))
        #expect(server.targets == ["POST /api/v1/auth/oauth/mobile/exchange"])
        let sent = try server.sent(0)
        #expect(sent.text == #"{"grant":"valid-grant","code_verifier":"verifier"}"#)
        #expect(sent["Content-Type"] == "application/json")
        for header in ["Authorization", "Cookie", "X-CSRF-Token"] { #expect(sent[header] == nil) }
    }

    @Test
    func theSecondStepOfTheAccountFollows() async throws {
        let (result, _) = try await exchange(.json(#"{"mfa_required": true, "mfa_token": "step"}"#))
        #expect(try result.get() == .needsCode(Secret("step")))
    }

    @Test(arguments: [
        (401, #"{"error": "invalid_grant"}"#, Failure.ssoExpired),
        (403, #"{"error": "link_required"}"#, .ssoLinkRequired),
        (403, #"{"error": "pending_approval"}"#, .ssoPendingApproval),
        (403, #"{"error": "account_disabled"}"#, .forbidden), (403, "User account is not available", .forbidden),
        (429, "", .rateLimited), (500, "OAuth sign-in failed", .server)
    ])
    func aRefusedGrantHasAReason(status: Int, body: String, failure: Failure) async throws {
        let (result, _) = try await exchange(.status(status, body))
        #expect(throws: failure) { try result.get() }
    }
}
