import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct LostAnswerTests {
    private let clock = TestClock()

    // MARK: Lost answers

    @Test
    func aReadWithoutAnAnswerIsAskedOnceMoreOnANewConnection() async throws {
        let server = try await StubServer { $0.connection == 1 ? .silence : .json("[2]") }
        let transport = try Transport.sample(server, clock: clock)
        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(10))

        clock.advance(by: .seconds(9))
        #expect(clock.rests.contains(.seconds(1)))
        clock.advance(by: .seconds(1))

        #expect(try await reading.limitedValue.body == Data("[2]".utf8))
        #expect(server.requests.map(\.connection) == [1, 2])
    }

    /// When one kept connection is dead, the others are, too.
    @Test
    func theSecondAttemptUsesNoneOfTheKeptConnections() async throws {
        let both = Latch()
        let server = try await StubServer { request in
            if request.target.hasSuffix("early") {
                await both.wait()
                return .json("{}")
            }
            return request.connection <= 2 ? .silence : .json("{}")
        }
        let transport = try Transport.sample(server, clock: clock)
        let early = try Call.sample(server, .get, "/api/v1/early")
        let warmUp = (0..<2).map { _ in Task { try await transport.send(early) } }
        try await server.request(1)
        both.open()
        for task in warmUp { _ = try await task.limitedValue }

        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        let first = try await server.request(2)
        try await clock.hasSleeper(for: .seconds(10))
        clock.advance(by: .seconds(10))
        _ = try await reading.limitedValue

        #expect(first.connection <= 2)
        #expect(server.requests.last?.connection == 3)
    }

    @Test
    func aSecondSilenceIsTheEnd() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(10))
        clock.advance(by: .seconds(10))
        try await server.request(1)

        // Three minutes in all, and ten seconds of them are over. There is no short wait any more.
        try await clock.hasSleeper(for: .seconds(170))
        #expect(clock.rests == [.seconds(170)])
        clock.advance(by: .seconds(170))

        await #expect(throws: Unanswered.failed(.network, left: true)) { try await reading.limitedValue }
        #expect(server.requests.count == 2)
    }

    @Test
    func theNextReadsUseTheNewConnection() async throws {
        let server = try await StubServer { $0.connection == 1 ? .silence : .json("{}") }
        let transport = try Transport.sample(server, clock: clock)
        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(10))
        clock.advance(by: .seconds(10))
        _ = try await reading.limitedValue

        _ = try await transport.send(try Call.sample(server))

        #expect(server.requests.map(\.connection) == [1, 2, 2])
    }

    @Test(arguments: [HTTPMethod.post, .put, .patch, .delete])
    func aWriteWithoutAnAnswerIsNeverRepeated(method: HTTPMethod) async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        let writing = Task { [call = try Call.sample(server, method)] in try await transport.send(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(180))
        #expect(clock.rests == [.seconds(180)])

        clock.advance(by: .seconds(180))

        await #expect(throws: Unanswered.failed(.network, left: true)) { try await writing.limitedValue }
        #expect(server.requests.count == 1)
    }

    @Test
    func aWriteIsNotRepeatedWhenTheServerHangsUp() async throws {
        let server = try await StubServer { _ in .hangUp }
        let transport = try Transport.sample(server, clock: clock)

        await #expect(throws: Unanswered.failed(.network, left: true)) {
            try await transport.send(try Call.sample(server, .post))
        }
        #expect(server.requests.count == 1)
    }

    @Test
    func aKeptConnectionThatTheServerHasClosedDoesNotFailTheNextRead() async throws {
        let server = try await StubServer()
        let transport = try Transport.sample(server, clock: clock)
        _ = try await transport.send(try Call.sample(server))
        server.hangUp()

        #expect(try await transport.send(try Call.sample(server)).isSuccess)
        #expect(server.requests.last?.connection == 2)
    }

    @Test
    func aServerThatRefusesConnectionsHasNotSeenTheRequest() async throws {
        let server = try await StubServer()
        let (transport, call) = (try Transport.sample(server, clock: clock), try Call.sample(server))
        await server.stop()

        await #expect(throws: Unanswered.failed(.network, left: false)) { try await transport.send(call) }
        #expect(server.requests.isEmpty)
    }

    /// The server takes the connection and never answers the greeting of TLS, so the request itself does not leave.
    @Test
    func aReadThatHasNotLeftIsNotAskedAgain() async throws {
        let server = try await StubServer()
        let transport = Transport(to: try Endpoint("https://127.0.0.1:\(server.port)"), client: .sample, clock: clock)
        let url = try #require(URL(string: "https://127.0.0.1:\(server.port)/api/v1/things"))
        let reading = Task { try await transport.send(Call(method: .get, url: url)) }
        try await server.connection()
        try await clock.hasSleeper(for: .seconds(10))

        clock.advance(by: .seconds(10))

        await #expect(throws: Unanswered.failed(.network, left: false)) { try await reading.limitedValue }
        #expect(server.connectionCount == 1)
    }

    // MARK: Patience

    @Test
    func theUsualPatienceIsTheOneOfTheIssue() {
        #expect(Patience.call == Patience(idle: .seconds(45), total: .seconds(180)))
        #expect(Patience.transfer == Patience(idle: .seconds(45), total: nil))
        #expect(Patience.recognition == Patience(idle: .seconds(120), total: .seconds(180)))
        #expect(Patience.upload(recognizes: true) == .recognition)
        #expect(Patience.upload(recognizes: false) == .transfer)
    }

    @Test(arguments: [Patience.call, .transfer, .recognition, .session])
    func theSystemGetsTheTimeForSilence(patience: Patience) throws {
        let url = try #require(URL(string: "https://example.org/api/v1/things"))

        let request = Transport.request(Call(method: .post, url: url, patience: patience))

        #expect(Duration.seconds(request.timeoutInterval) == patience.idle)
    }

    /// The system measures the silence with a clock that goes on while the app is suspended.
    @Test
    func aSuspensionIsNoSilenceForARequestAboutTheSession() {
        #expect(Patience.session.idle > .seconds(3600))
        #expect(Patience.session.total == .seconds(60))
    }

    /// The app was suspended, and the answer has arrived in the meantime.
    @Test(arguments: [Duration.milliseconds(60_200), .seconds(75)])
    func anAlarmThatIsTooLateLeavesTimeToReadTheAnswer(wakesAfter: Duration) async throws {
        let held = Latch()
        let server = try await StubServer { _ in
            await held.wait()
            return .json("[1]")
        }
        let transport = try Transport.sample(server, clock: clock)
        var call = try Call.sample(server, .post)
        call.patience = .session
        let writing = Task { [call] in try await transport.sendAlone(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(60))

        clock.advance(by: wakesAfter)
        try await clock.hasSleeper(for: .seconds(5))
        held.open()

        #expect(try await writing.limitedValue.body == Data("[1]".utf8))
    }

    @Test
    func anAlarmThatIsTooLateStillEndsARequestWithoutAnAnswer() async throws {
        let server = try await StubServer { _ in .silence }
        let transport = try Transport.sample(server, clock: clock)
        var call = try Call.sample(server, .post)
        call.patience = .session
        let writing = Task { [call] in try await transport.sendAlone(call) }
        try await server.request(0)
        try await clock.hasSleeper(for: .seconds(60))

        clock.advance(by: .seconds(75))
        try await clock.hasSleeper(for: .seconds(5))
        clock.advance(by: .seconds(5))

        await #expect(throws: Unanswered.failed(.network, left: true)) { try await writing.limitedValue }
    }

    @Test
    func theShortWaitDoesNotCutOffABodyThatHasStarted() async throws {
        let rest = Latch()
        let server = try await StubServer { _ in .slow("[1,", then: "2]", after: rest) }
        let transport = try Transport.sample(server, clock: clock)
        let reading = Task { [call = try Call.sample(server)] in try await transport.send(call) }
        try await server.request(0)
        try await clock.hasNoSleeper(for: .seconds(10))

        clock.advance(by: .seconds(170))
        rest.open()

        #expect(try await reading.limitedValue.body == Data("[1,2]".utf8))
        #expect(server.requests.count == 1)
    }

    @Test
    func aBodyThatStallsEndsTheRequest() async throws {
        let never = Latch()
        defer { never.open() }
        let server = try await StubServer { $0.method == "GET" ? .slow("[1,", then: "2]", after: never) : .json("{}") }
        let transport = try Transport.sample(server, clock: clock)
        // Opens the connection, which can take long on a busy machine.
        _ = try await transport.send(try Call.sample(server, .post))
        var call = try Call.sample(server)
        call.patience.idle = .seconds(2)

        await #expect(throws: Unanswered.failed(.network, left: true)) { try await transport.send(call) }
        try await server.request(1)
        #expect(server.requests.count == 2)
    }

    @Test
    func aDownloadHasNoLimitForTheWholeTransfer() async throws {
        let rest = Latch()
        let server = try await StubServer { _ in
            .slow("first ", then: "second", after: rest, type: "application/octet-stream")
        }
        let transport = try Transport.sample(server, clock: clock)
        let folder = try Folder()
        var call = try Call.sample(server)
        call.patience = .transfer
        let loading = Task { [call] in try await transport.download(call, to: Target(file: folder.file("photo"))) }
        try await server.request(0)
        try await clock.hasNoSleeper(for: .seconds(10))

        #expect(clock.rests.isEmpty)
        rest.open()

        #expect(try await loading.limitedValue.isSuccess)
        #expect(try folder.text("photo") == "first second")
    }
}
