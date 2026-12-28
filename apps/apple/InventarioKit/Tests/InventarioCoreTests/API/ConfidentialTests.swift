import Foundation
import Testing

@testable import InventarioCore

/// A password or a token in a description ends up in a log or a crash report.
struct ConfidentialTests {
    private func texts(of value: Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        let children = Mirror(reflecting: value).children.map(\.value)
        return ["\(value)", String(reflecting: value), dumped, String(describing: children)]
    }

    private func expectHidden(_ value: Any, sourceLocation: SourceLocation = #_sourceLocation) {
        for text in texts(of: value) { #expect(!text.contains("hidden"), sourceLocation: sourceLocation) }
    }

    @Test
    func linkedAccountEmailsStayOutOfDescriptions() throws {
        let accounts = ConnectedAccounts(
            offer: .null, identities: .object([
                "identities": .list([.object(["provider": "google", "email": "hidden@example.org"])])
            ])
        )
        expectHidden(accounts)
        expectHidden(try #require(accounts.linked.first))
    }

    @Test
    func noDescriptionTellsASecret() throws {
        let secret = Secret("hidden")
        let session = Session(
            account: Account(id: "1", name: "hidden", email: "hidden@example.org"), access: secret, refresh: secret,
            csrf: secret, expiresAt: .distantFuture
        )
        let url = try #require(URL(string: "https://example.org/api/v1/files/download/files/1?sig=hidden"))
        let response = try #require(HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil, headerFields: ["Set-Cookie": "refresh_token=hidden"]
        ))

        let account = Account(id: "1", name: "hidden", email: "hidden@example.org")
        let endpoint = try Endpoint("https://example.org")
        let link = try #require(endpoint.api(link: "/api/v1/files/download/files/1?sig=hidden"))

        expectHidden(secret)
        expectHidden(session)
        expectHidden(account)
        expectHidden(SignInResult.signedIn(account))
        expectHidden(link)
        expectHidden(SignInResult.needsCode(secret))
        expectHidden(SavedConnection(endpoint: endpoint, scope: "scope", session: session))
        expectHidden(JSONValue.object(["access_token": "hidden", "deeper": ["hidden"], "hidden": 1]))
        expectHidden(JSONObject(dictionaryLiteral: ("access_token", "hidden")))
        expectHidden(ScannedProduct(values: ["name": "hidden"]))
        expectHidden(Call(method: .post, url: url, body: .json(["password": "hidden"]), headers: ["Cookie": "hidden"]))
        expectHidden(Answer(response: response, body: Data("hidden".utf8)))
        expectHidden(Member(account: account, role: .owner))
        expectHidden(SentInvitation(id: "1", token: "hidden", email: "hidden@example.org", role: .user, expires: nil))
    }

    @Test
    func anErrorTellsOnlyItsKind() async throws {
        let server = try await StubServer { _ in .status(500, "hidden", headers: ["Set-Cookie: refresh_token=hidden"]) }
        let session = Session(
            account: .sample, access: Secret("hidden"), refresh: Secret("hidden"), csrf: Secret("hidden"),
            expiresAt: .distantFuture
        )
        let connection = Connection(to: try Endpoint(server.address), on: .inventory, client: .sample, session: session)
        let folder = try Folder()
        let link = "/api/v1/files/download/files/1?sig=hidden"

        let errors = [
            await #expect(throws: Failure.self) { try await connection.api(Things.list) },
            await #expect(throws: Failure.self) {
                try await connection.fetch(Things.file, at: link, to: folder.file("a"))
            },
            await #expect(throws: Failure.self) { try await connection.login(email: "a", password: Secret("hidden")) }
        ]

        for error in errors {
            let error = try #require(error)
            expectHidden(error)
            #expect(!error.localizedDescription.contains("hidden"))
            #expect(!String(describing: (error as NSError).userInfo).contains("hidden"))
        }
        expectHidden(connection)
    }
}
