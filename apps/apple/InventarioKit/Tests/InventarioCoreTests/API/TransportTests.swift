import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct TransportTests {
    private let clock = TestClock()

    // MARK: Origins

    @Test(arguments: ["http://localhost:%d/api/v1/things", "http://127.0.0.1:1/api/v1/things", "https://127.0.0.1:%d/"])
    func anotherOriginIsRefusedBeforeSending(address: String) async throws {
        let server = try await StubServer()
        let transport = try Transport.sample(server, clock: clock)
        let url = try #require(URL(string: address.replacing("%d", with: "\(server.port)")))

        await #expect(throws: Unanswered.failed(.unexpected, left: false)) {
            try await transport.send(Call(method: .get, url: url, headers: ["Authorization": "Bearer a"]))
        }
        #expect(server.requests.isEmpty)
    }

    @Test(arguments: [301, 302, 303, 307, 308])
    func aRedirectIsAnAnswerAndIsNotFollowed(status: Int) async throws {
        let other = try await StubServer()
        let server = try await StubServer { _ in .status(status, headers: ["Location: \(other.address)/stolen"]) }
        let transport = try Transport.sample(server, clock: clock)

        #expect(try await transport.send(try Call.sample(server)).response.statusCode == status)
        #expect(try await transport.send(try Call.sample(server, .post)).response.statusCode == status)
        #expect(server.requests.count == 2)
        #expect(other.requests.isEmpty)
    }

    /// The system answers such a challenge by sending the request once more, and a refresh token works only once.
    @Test(arguments: ["Basic realm=\"x\"", "Digest realm=\"x\", nonce=\"1\"", "Negotiate", "NTLM"])
    func aChallengeForAPasswordDoesNotRepeatTheRequest(challenge: String) async throws {
        let server = try await StubServer { _ in .status(401, headers: ["WWW-Authenticate: \(challenge)"]) }
        let transport = try Transport.sample(server, clock: clock)

        #expect(try await transport.send(try Call.sample(server, .post)).response.statusCode == 401)
        #expect(server.requests.count == 1)
    }

    @Test
    func cookiesOfAnAnswerAreNotKept() async throws {
        let server = try await StubServer { _ in .json("{}", headers: ["Set-Cookie: refresh_token=x; Path=/"]) }
        let transport = try Transport.sample(server, clock: clock)
        _ = try await transport.send(try Call.sample(server))
        _ = try await transport.send(try Call.sample(server))

        #expect(try server.sent(1)["Cookie"] == nil)
    }

    @Test
    func anAnswerIsNotKeptForTheNextRead() async throws {
        let server = try await StubServer { _ in
            .json("{}", headers: [
                "Cache-Control: max-age=3600", "ETag: \"1\"", "Last-Modified: Mon, 01 Jan 2024 00:00:00 GMT"
            ])
        }
        let transport = try Transport.sample(server, clock: clock)
        _ = try await transport.send(try Call.sample(server))
        _ = try await transport.send(try Call.sample(server))

        #expect(server.requests.count == 2)
        #expect(try server.sent(1)["If-None-Match"] == nil)
    }

    @Test
    func theServerLearnsTheAppAndTheDevice() async throws {
        let server = try await StubServer()
        _ = try await Transport.sample(server, clock: clock).send(try Call.sample(server))

        #expect(try server.sent(0)["User-Agent"] == "Inventario/1.2 (iPhone; iOS 26.3)")
    }

    // MARK: Certificates

    @Test
    func aCertificateThatNobodyVouchesForIsRefused() async throws {
        let server = try await StubServer(tls: try TestIdentity.options())
        let endpoint = try Endpoint("https://127.0.0.1:\(server.port)")
        let transport = Transport(to: endpoint, client: .sample, clock: clock)
        let url = try #require(URL(string: "https://127.0.0.1:\(server.port)/api/v1/things"))

        await #expect(throws: Unanswered.failed(.certificate, left: false)) {
            try await transport.send(Call(method: .get, url: url, headers: ["Authorization": "Bearer a"]))
        }
        #expect(server.requests.isEmpty)
    }

    // MARK: The end

    @Test
    func closingCancelsWhatIsUnderWayAndRefusesTheRest() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        let writing = Task { [call = try Call.sample(server, .post)] in try await transport.send(call) }
        try await server.request(0)

        await transport.close()

        await #expect(throws: Unanswered.canceled) { try await writing.limitedValue }
        await #expect(throws: Unanswered.canceled) { try await transport.send(try Call.sample(server)) }
        await #expect(throws: Unanswered.canceled) { try await transport.sendAlone(try Call.sample(server, .post)) }
        #expect(server.requests.count == 1)
    }

    /// Such a request is on a session of its own, which ends only with its request.
    @Test
    func closingAlsoCancelsARequestThatIsAlone() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        var call = try Call.sample(server, .post)
        // Longer than the time limit of the test.
        call.patience.idle = .seconds(600)
        let writing = Task { [call] in try await transport.sendAlone(call) }
        try await server.request(0)

        await transport.close()

        await #expect(throws: Unanswered.canceled) { try await writing.limitedValue }
    }

    @Test
    func cancelingTheCallerCancelsItsRequest() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        try await server.request(0)

        reading.cancel()

        await #expect(throws: Unanswered.canceled) { try await reading.limitedValue }
        #expect(server.requests.count == 1)
    }

    /// A cancellation can come at any moment between the creation of a request and its start.
    @Test
    func everyCanceledRequestEnds() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        let call = try Call.sample(server)

        for round in 0..<500 {
            let reading = Task { try await transport.send(call) }
            // Another thread has to do it at once. A sleep would always miss the moment.
            let moment = ContinuousClock.now + .microseconds(round % 200)
            while ContinuousClock.now < moment {}
            reading.cancel()
            await #expect(throws: Unanswered.canceled) { try await reading.limitedValue }
        }
    }

    /// Downloads that wait for their turn have not been sent, so the silence does not count for them.
    @Test
    func manyDownloadsDoNotHoldUpACall() async throws {
        let open = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("file") { await open.wait() }
            return .json("{}")
        }
        let transport = try Transport.sample(server, clock: clock)
        let folder = try Folder()
        let call = try Call.sample(server, .get, "/api/v1/file")
        let loading = (0..<20).map { number in
            Task { try await transport.download(call, to: Target(file: folder.file("\(number)"))) }
        }
        try await server.request(7)

        #expect(try await transport.send(try Call.sample(server)).isSuccess)
        #expect(server.requests.count == 9)
        open.open()

        for task in loading { #expect(try await task.limitedValue.isSuccess) }
        #expect(try folder.names.count == 20)
    }
}
