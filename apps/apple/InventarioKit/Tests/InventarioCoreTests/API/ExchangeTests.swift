import Foundation
import Testing

@testable import InventarioCore

/// The moments that a request on a real connection meets only by chance.
struct ExchangeTests {
    private let exchange = Exchange()
    private let told = Watched<[Exchange.Outcome]>([])

    private func start() -> Bool {
        exchange.start(onAnswer: {}, onEnd: { [told] outcome in told.change { $0.append(outcome) } })
    }

    private func answer(_ status: Int = 200) throws -> HTTPURLResponse {
        let url = try #require(URL(string: "https://example.org/api/v1/things"))
        return try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
    }

    /// The only outcome. A second one would stop the app.
    private func outcome() throws -> Exchange.Outcome {
        try #require(told.value.count == 1)
        return told.value[0]
    }

    @Test
    func aTaskThatEndsBeforeItsStartIsNotStarted() throws {
        exchange.end(URLError(.cancelled))

        #expect(!start())
        #expect(throws: Unanswered.self) { try outcome().get() }
    }

    @Test
    func theEndIsToldOnce() throws {
        #expect(start())
        #expect(exchange.begin(try answer()))
        exchange.end(nil)
        exchange.end(URLError(.cancelled))

        #expect(try outcome().get()?.isSuccess == true)
    }

    @Test
    func anAnswerThatHasBegunIsNoSilence() throws {
        #expect(start())
        #expect(exchange.begin(try answer()))

        #expect(!exchange.giveUp(.silence))
        #expect(exchange.take(Data("[1]".utf8)))
        exchange.end(nil)

        #expect(try outcome().get()?.body == Data("[1]".utf8))
    }

    /// The request is asked once more by now, so its first answer must not count.
    @Test
    func anAnswerAfterTheSilenceIsNotWanted() throws {
        #expect(start())
        #expect(exchange.giveUp(.silence))

        #expect(!exchange.begin(try answer()))
        #expect(!exchange.take(Data("[1]".utf8)))
        exchange.end(URLError(.cancelled))

        #expect(try outcome().get() == nil)
    }

    @Test
    func theFirstReasonToGiveUpCounts() throws {
        #expect(start())
        #expect(exchange.giveUp(.exhaustion))
        #expect(!exchange.giveUp(.silence))
        #expect(!exchange.giveUp(.exhaustion))
        exchange.end(URLError(.cancelled))

        #expect(throws: Unanswered.failed(.network, left: true)) { try outcome().get() }
    }

    /// Nil stands for metrics that never came.
    @Test(arguments: [
        (nil, true), ([], true), ([nil], false), ([nil, nil], false), ([.now], true), ([nil, .now], true)
    ] as [([Date?]?, Bool)])
    func aRequestHasLeftUnlessTheSystemSaysThatItHasNot(departures: [Date?]?, hasLeft: Bool) throws {
        #expect(start())
        if let departures { exchange.measure(departures) }
        exchange.end(URLError(.networkConnectionLost))

        #expect(throws: Unanswered.failed(.network, left: hasLeft)) { try outcome().get() }
    }

    /// Nobody has asked for it, so it is a lost answer like any other. A renewal then ends the session.
    @Test
    func aCancellationByTheSystemIsALostAnswer() throws {
        #expect(start())
        exchange.end(URLError(.cancelled))

        #expect(throws: Unanswered.failed(.network, left: true)) { try outcome().get() }
    }
}
