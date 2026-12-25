import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ConnectionTests {
    // MARK: Requests

    @Test
    func aReadCarriesTheTokenAndTheCookie() async throws {
        let server = try await StubServer()
        let query = [URLQueryItem(name: "q", value: "a+b&c")]
        _ = try await Connection.sample(server).api(Things.one, "my home", "a/b", query: query)

        let request = try server.sent(0)
        #expect(request.target == "/api/v1/g/my%20home/things/a%2Fb?q=a%2Bb%26c")
        #expect(request["Authorization"] == "Bearer access-A")
        #expect(request["Cookie"] == "refresh_token=refresh-A")
        #expect(request["Accept"] == "application/json")
        #expect(request["X-CSRF-Token"] == nil)
        #expect(request["Origin"] == nil)
    }

    @Test
    func aWriteAlsoCarriesTheTokenAgainstForgedRequests() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        _ = try await connection.api(Things.create, body: ["name": "Lamp"])
        _ = try await connection.api(Things.create)

        #expect(try server.sent(0)["X-CSRF-Token"] == "csrf-A")
        #expect(try server.sent(0)["Cookie"] == "refresh_token=refresh-A")
        #expect(try server.sent(0)["Content-Type"] == "application/json")
        #expect(try server.sent(0).text == #"{"name":"Lamp"}"#)
        #expect(try server.sent(1)["Content-Type"] == nil)
        #expect(try server.sent(1)["Content-Length"] == "0")
    }

    @Test
    func anOperatorNamesTheServerAndHasNoTokenAgainstForgedRequests() async throws {
        let server = try await StubServer()
        let session = Session(
            account: .sample, access: Secret("access"), refresh: Secret("refresh"), csrf: nil, expiresAt: .distantFuture
        )
        _ = try await Connection.sample(server, prefix: "/proxy", on: .operator, session: session).api(Things.create)

        let request = try server.sent(0)
        #expect(request.target == "/proxy/api/v1/things")
        #expect(request["Cookie"] == "backoffice_refresh_token=refresh")
        #expect(request["Origin"] == server.address)
        #expect(request["X-CSRF-Token"] == nil)
    }

    @Test(arguments: [
        ("", "{}"), (" \n", "{}"), ("null", "{}"), (#""done""#, "{}"), ("[1,2]", #"{"data":[1,2]}"#),
        (#"{"a":1.50}"#, #"{"a":1.50}"#)
    ])
    func everyAnswerIsAnObject(body: String, expected: String) async throws {
        let server = try await StubServer { _ in .json(body) }

        #expect(try await Connection.sample(server).api(Things.list).json == Data(expected.utf8))
    }

    @Test(arguments: ["<html></html>", "{", "12", "true"])
    func anAnswerThatIsNoJSONObjectIsUnexpected(body: String) async throws {
        let server = try await StubServer { _ in .json(body) }

        await #expect(throws: Failure.unexpected) { try await Connection.sample(server).api(Things.list) }
    }

    @Test
    func theReasonOfTheServerComesBeforeTheStatus() async throws {
        let server = try await StubServer { _ in .status(422, #"{"errors": [{"code": "group.last_owner"}]}"#) }

        await #expect(throws: Failure.lastOwner) { try await Connection.sample(server).api(Things.create) }
    }

    @Test
    func aCallWithoutASessionSendsNothing() async throws {
        let server = try await StubServer()

        await #expect(throws: Failure.expired) { try await Connection.sample(server, session: nil).api(Things.list) }
        #expect(server.requests.isEmpty)
    }

    @Test
    func aParameterThatWouldLeadElsewhereIsRefused() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)

        for parameter in ["", ".", ".."] {
            await #expect(throws: Failure.unexpected) { try await connection.api(Things.one, "home", parameter) }
        }
        await #expect(throws: Failure.unexpected) { try await connection.api(Things.one, "home") }
        await #expect(throws: Failure.unexpected) { try await connection.api(Things.list, "home") }
        #expect(server.requests.isEmpty)
    }

    // MARK: Checking a server

    @Test
    func checkingAServerIsAnonymousAndDoesNotFollowRedirects() async throws {
        let other = try await StubServer { _ in .json(#"{"public_scan": true, "plans": false}"#) }
        let server = try await StubServer { _ in
            .status(307, headers: ["Location: \(other.address)/api/v1/feature-flags"])
        }

        await #expect(throws: Failure.unexpected) { try await Connection.sample(server).probe() }
        try await Connection.sample(other).probe()

        #expect(server.targets == ["GET /api/v1/feature-flags"])
        #expect(other.targets == ["GET /api/v1/feature-flags"])
        for header in ["Authorization", "Cookie", "X-CSRF-Token", "Origin"] {
            #expect(try other.sent(0)[header] == nil)
        }
    }

    @Test(arguments: [
        Reply.json(#"{"public_scan": true}"#), .json(#"{"public_scan": "true", "plans": "false"}"#), .json("[]"),
        .json("<html></html>"), .json(""), .status(401), .status(404)
    ])
    func anythingElseIsNoInventarioServer(reply: Reply) async throws {
        let server = try await StubServer { _ in reply }

        await #expect(throws: Failure.unexpected) { try await Connection.sample(server, session: nil).probe() }
    }

    @Test(arguments: [500, 502, 503])
    func aServerWithAProblemCanHaveTheRightAddress(status: Int) async throws {
        let server = try await StubServer { _ in .status(status) }

        await #expect(throws: Failure.server) { try await Connection.sample(server, session: nil).probe() }
    }

    @Test
    func aServerThatCannotBeReachedIsAProblemOfTheNetwork() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server, session: nil)
        await server.stop()

        await #expect(throws: Failure.network) { try await connection.probe() }
    }

    // MARK: The end

    @Test
    func aClosedConnectionSendsNothing() async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        await connection.close()

        await #expect(throws: CancellationError.self) { try await connection.api(Things.list) }
        await #expect(throws: CancellationError.self) { try await connection.ask(Things.list) }
        #expect(server.requests.isEmpty)
    }

    @Test
    func cancelingACallCancelsItsRequest() async throws {
        let server = try await StubServer { _ in .silence }
        let connection = try Connection.sample(server)
        let call = Task { try await connection.api(Things.create) }
        try await server.request(0)

        call.cancel()

        await #expect(throws: CancellationError.self) { try await call.limitedValue }
    }
}
