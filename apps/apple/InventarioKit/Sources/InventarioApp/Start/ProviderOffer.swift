import InventarioCore
import Observation

/// The providers that a server offers for signing in.
@Observable
final class ProviderOffer {
    /// The pauses before a request that has failed is repeated. After the last one, only the network and the return of
    /// the app lead to another request.
    static let pauses: [Duration] = [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32)]
    /// The time between the answer and the first tap on a provider that counts. The buttons push the fields down when
    /// they come, and a tap on a field could hit one of them.
    static let settling = Duration.milliseconds(500)

    /// Nil until it is known whether there are any. After a failure there are none for now.
    private(set) var providers: [SignInProvider]?
    private(set) var takesTaps = false
    private var hasAnswer = false
    private let request: () async throws -> [SignInProvider]
    private let networkReturns: () -> AsyncStream<Void>
    private let clock: any Clock<Duration>

    init(
        networkReturns: @escaping () -> AsyncStream<Void> = { NetworkWatch().returns() },
        clock: any Clock<Duration> = ContinuousClock(), request: @escaping () async throws -> [SignInProvider]
    ) {
        self.networkReturns = networkReturns
        self.clock = clock
        self.request = request
    }

    /// Asks the server until it has answered: again after each of the pauses, and when the network returns. An account
    /// without a password has no other way in, so every failure counts. A later call goes on with what is left to do.
    func follow() async {
        if !hasAnswer { await askUntilAnswered() }
        guard hasAnswer, !takesTaps, (try? await clock.sleep(for: Self.settling)) != nil else { return }
        takesTaps = true
    }

    private func askUntilAnswered() async {
        // When to ask, and whether that is because of the network.
        let (occasions, occasion) = AsyncStream.makeStream(of: Bool.self, bufferingPolicy: .bufferingNewest(1))
        // The network can return while the first request is still under way.
        let returns = networkReturns()
        let watch = Task { for await _ in returns { occasion.yield(true) } }
        var pause: Task<Void, Never>?
        defer {
            watch.cancel()
            pause?.cancel()
        }
        var pauses = Self.pauses[...]
        occasion.yield(false)
        for await isReturn in occasions {
            pause?.cancel()
            await ask()
            guard !hasAnswer, !Task.isCancelled else { return }
            if isReturn { pauses = Self.pauses[...] }
            guard let length = pauses.popFirst() else { continue }
            pause = Task { [clock] in
                if (try? await clock.sleep(for: length)) != nil { occasion.yield(false) }
            }
        }
    }

    private func ask() async {
        do {
            providers = try await request()
            hasAnswer = true
        } catch {
            // The request ends in the background, and it begins anew after it.
            if !Task.isCancelled { providers = providers ?? [] }
        }
    }
}
