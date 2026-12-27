import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct ProviderOfferTests {
    /// A server that gives its answers in their order.
    private final class Server {
        var answers: [Result<[SignInProvider], Failure>]
        private(set) var count = 0
        let (returns, network) = AsyncStream.makeStream(of: Void.self)
        let clock: any Clock<Duration>

        /// The clock of a test that does not name one has no pause between two requests.
        init(
            _ answers: [Result<[SignInProvider], Failure>],
            clock: any Clock<Duration> = NappingClock(wakesAfter: ProviderOffer.settling) { _ in }
        ) {
            self.answers = answers
            self.clock = clock
        }

        lazy var offer = ProviderOffer(networkReturns: { self.returns }, clock: clock, request: {
            self.count += 1
            return try self.answers.removeFirst().get()
        })

        /// Waits until there were `count` requests and the last one has failed, or until the time of the test is over.
        func fails(_ count: Int) async {
            while !Task.isCancelled, self.count < count || offer.providers == nil { await Task.yield() }
        }
    }

    /// Waits until something is so, or until the time of the test is over.
    private func wait(until isMet: () -> Bool) async {
        while !Task.isCancelled, !isMet() { await Task.yield() }
    }

    private func sample() throws -> [SignInProvider] { [try #require(.sample("google"))] }

    @Test
    func theServerIsAskedOnce() async throws {
        let server = Server([.success(try sample())])
        #expect(server.offer.providers == nil)

        await server.offer.follow()
        await server.offer.follow()

        #expect(server.offer.providers == (try sample()))
        #expect(server.count == 1)
    }

    @Test
    func aRequestIsRepeatedWhenTheNetworkReturns() async throws {
        let server = Server([.failure(.network), .failure(.network), .success(try sample())])
        let following = Task { await server.offer.follow() }
        await server.fails(1)
        #expect(server.offer.providers == [])

        server.network.yield()
        await server.fails(2)
        server.network.yield()
        await following.value

        #expect(server.offer.providers == (try sample()))
        #expect(server.count == 3)
    }

    /// `Failure.missing` can come from a proxy while the server behind it is down.
    @Test(arguments: [Failure.network, .localNetworkDenied, .server, .missing])
    func aRequestIsRepeatedAfterAPause(failure: Failure) async throws {
        let clock = NotingClock()
        let server = Server([.failure(failure), .failure(failure), .success(try sample())], clock: clock)

        await server.offer.follow()

        #expect(server.offer.providers == (try sample()))
        #expect(clock.noted == [.seconds(2), .seconds(4), ProviderOffer.settling])
    }

    @Test
    func theNetworkEndsThePauseThatIsUnderWay() async {
        let clock = PatientClock()
        let server = Server([.failure(.network), .failure(.network)], clock: clock)
        let following = Task { await server.offer.follow() }
        await wait { clock.begun == 1 }

        server.network.yield()
        await wait { clock.begun == 2 && clock.underWay == 1 }

        // Two pauses would lead to two requests.
        #expect(clock.underWay == 1)
        #expect(server.count == 2)
        following.cancel()
        await following.value
        // A canceled pause ends a moment later, in a task of its own.
        await wait { clock.underWay == 0 }
        #expect(clock.underWay == 0)
    }

    @Test
    func aTapCountsSomeTimeAfterTheAnswer() async throws {
        let server = Server([.success(try sample())])
        #expect(!server.offer.takesTaps)
        await server.offer.follow()
        #expect(server.offer.takesTaps)
    }

    @Test
    func theTimeBeforeTheFirstTapBeginsAnewWithTheReturnOfTheApp() async throws {
        let clock = PatientClock()
        let server = Server([.success(try sample())], clock: clock)
        for visit in 1...2 {
            let following = Task { await server.offer.follow() }
            await wait { clock.begun == visit }
            #expect(server.offer.providers == (try sample()))
            #expect(!server.offer.takesTaps)
            following.cancel()
            await following.value
            #expect(!server.offer.takesTaps)
        }
        #expect(clock.begun == 2)
        #expect(server.count == 1)
    }

    @Test
    func thePausesEndAndBeginAnewWithTheNetwork() async throws {
        let clock = NotingClock()
        let round = 1 + ProviderOffer.pauses.count
        let server = Server(Array(repeating: .failure(.network), count: 2 * round), clock: clock)
        let following = Task { await server.offer.follow() }
        await server.fails(round)
        for _ in 0..<100 { await Task.yield() }
        #expect(server.count == round)
        #expect(clock.noted == ProviderOffer.pauses)

        server.network.yield()
        await server.fails(2 * round)
        #expect(clock.noted == ProviderOffer.pauses + ProviderOffer.pauses)
        following.cancel()
        await following.value
    }

    @Test
    func aLaterLookAsksAgain() async throws {
        let server = Server([.failure(.server), .success(try sample())])
        let following = Task { await server.offer.follow() }
        await server.fails(1)
        following.cancel()
        await following.value
        #expect(server.offer.providers == [])

        await server.offer.follow()
        #expect(server.offer.providers == (try sample()))
    }

    @Test
    func nothingIsKnownAfterACanceledRequest() async {
        var hasBegun = false
        let offer = ProviderOffer(networkReturns: { AsyncStream { _ in } }, request: {
            hasBegun = true
            try await Task.sleep(for: .seconds(3600))
            return []
        })
        let following = Task { await offer.follow() }
        await wait { hasBegun }
        following.cancel()
        await following.value

        #expect(offer.providers == nil)
    }
}
