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

        init(_ answers: Result<[SignInProvider], Failure>...) { self.answers = answers }

        lazy var offer = ProviderOffer(networkReturns: { self.returns }, request: {
            self.count += 1
            return try self.answers.removeFirst().get()
        })
    }

    private func sample() throws -> [SignInProvider] { [try #require(.sample("google"))] }

    @Test
    func theServerIsAskedOnce() async throws {
        let server = Server(.success(try sample()))
        #expect(server.offer.providers == nil)

        await server.offer.follow()
        await server.offer.follow()

        #expect(server.offer.providers == (try sample()))
        #expect(server.count == 1)
    }

    @Test(arguments: [Failure.network, .localNetworkDenied])
    func aRequestThatDidNotArriveIsRepeatedWhenTheNetworkReturns(failure: Failure) async throws {
        let server = Server(.failure(failure), .failure(.network), .success(try sample()))
        let following = Task { await server.offer.follow() }
        while server.offer.providers == nil { await Task.yield() }
        #expect(server.offer.providers == [])

        server.network.yield()
        while server.count == 1 { await Task.yield() }
        server.network.yield()
        await following.value

        #expect(server.offer.providers == (try sample()))
        #expect(server.count == 3)
    }

    @Test
    func anotherFailureWaitsForTheNextLook() async throws {
        let server = Server(.failure(.server), .success(try sample()))
        await server.offer.follow()
        #expect(server.offer.providers == [])

        await server.offer.follow()
        #expect(server.offer.providers == (try sample()))
    }

    @Test
    func nothingIsKnownAfterACanceledRequest() async {
        let offer = ProviderOffer(networkReturns: { AsyncStream { _ in } }, request: {
            try await Task.sleep(for: .seconds(3600))
            return []
        })
        let following = Task { await offer.follow() }
        await Task.yield()
        following.cancel()
        await following.value

        #expect(offer.providers == nil)
    }
}
