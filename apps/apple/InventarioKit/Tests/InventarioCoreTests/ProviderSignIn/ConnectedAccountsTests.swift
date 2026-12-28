import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ConnectedAccountsTests {
    private func provider() throws -> SignInProvider {
        try #require(SignInProvider(name: "oidc", label: "Sample ID"))
    }

    @Test
    func theOfferAndLinkedIdentitiesMakeOneList() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("providers") {
                return .json("""
                    {"providers":[{"name":"oidc","display_name":"Example"},
                        {"name":"google","display_name":"Google"}],"can_link":false}
                    """)
            }
            return .json("""
                {"identities":[{"provider":"oidc","email":"other@example.org"},{"provider":"github"}]}
                """)
        }
        let accounts = try await Connection.sample(server).connectedAccounts()
        #expect(accounts.linked.map(\.provider.label) == ["Example", "GitHub"])
        #expect(accounts.linked.first?.email == "other@example.org")
        #expect(accounts.available.map(\.id) == ["google"])
        #expect(!accounts.canLink)
    }

    @Test
    func anOlderServerHasNoRow() async throws {
        let server = try await StubServer { _ in .status(404) }
        #expect(try await Connection.sample(server).connectedAccounts().isEmpty)
    }

    @Test
    func connectingProvesTheOpenSession() async throws {
        let server = try await StubServer { _ in .status(204) }
        let connection = try Connection.sample(server)
        let web = TestWebSession { $0.address("grant=sample") }
        try await connection.connect(provider(), in: web) {}
        let visit = try await web.visit
        #expect(visit["purpose"] == "link")
        #expect(server.targets == ["POST /api/v1/auth/oauth/mobile/link"])
        let request = try server.sent(0)
        #expect(request["Authorization"] == "Bearer access-A")
        #expect(request["Cookie"] == "refresh_token=refresh-A")
        let body = try JSONValue(json: request.body)
        #expect(body["grant"] == "sample")
        #expect(body["code_verifier"].text.count == 43)
    }

    @Test
    func aRefusedSessionIsRenewedOnce() async throws {
        let server = try await StubServer { request in
            if request.target == "/api/v1/auth/refresh" { return .signedIn("B") }
            return request["Cookie"] == "refresh_token=refresh-B" ? .status(204) : .status(401)
        }
        let connection = try Connection.sample(server)
        let web = TestWebSession { $0.address("grant=sample") }
        try await connection.connect(provider(), in: web) {}
        #expect(server.targets == [
            "POST /api/v1/auth/oauth/mobile/link", "POST /api/v1/auth/refresh", "POST /api/v1/auth/oauth/mobile/link"
        ])
        #expect(try server.sent(2)["Authorization"] == "Bearer access-B")
    }

    @Test(arguments: [
        (400, "{}", Failure.ssoExpired),
        (409, #"{"error":"second_account"}"#, .ssoSecondAccount),
        (409, "{}", .ssoTaken)
    ])
    func eachRefusalHasItsOwnReason(status: Int, body: String, failure: Failure) async throws {
        let server = try await StubServer { _ in .status(status, body) }
        let connection = try Connection.sample(server)
        let web = TestWebSession { $0.address("grant=sample") }
        await #expect(throws: failure) { try await connection.connect(provider(), in: web) {} }
        #expect(server.requests.count == 1)
    }

    @Test
    func dismissalBeforeTheHandoffSendsNothing() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        let web = TestWebSession { $0.address("grant=sample") }
        await #expect(throws: CancellationError.self) {
            try await connection.connect(provider(), in: web) { throw CancellationError() }
        }
        #expect(server.requests.isEmpty)
    }

    @Test
    func theLastSignInCannotBeDisconnected() async throws {
        let server = try await StubServer { _ in .status(409) }
        let connection = try Connection.sample(server)
        await #expect(throws: Failure.lastSignIn) { try await connection.disconnect(provider()) }
        #expect(server.targets == ["DELETE /api/v1/auth/oauth/oidc"])
    }
}
