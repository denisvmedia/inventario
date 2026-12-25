import InventarioCore
import Observation

/// The providers that a server offers for signing in.
@Observable
final class ProviderOffer {
    /// Nil until it is known whether there are any. After a failure there are none for now.
    private(set) var providers: [SignInProvider]?
    private var hasAnswer = false
    private let request: () async throws -> [SignInProvider]
    private let networkReturns: () -> AsyncStream<Void>

    init(
        networkReturns: @escaping () -> AsyncStream<Void> = { NetworkWatch().returns() },
        request: @escaping () async throws -> [SignInProvider]
    ) {
        self.networkReturns = networkReturns
        self.request = request
    }

    /// Asks the server, and asks again when the network returns after a request that did not reach it. Ends as soon as
    /// there is nothing to wait for. A later call asks again unless the server has answered.
    func follow() async {
        guard !hasAnswer else { return }
        // The network can return while the first request is still under way.
        let returns = networkReturns()
        guard await isUnreachable() else { return }
        for await _ in returns {
            guard await isUnreachable() else { return }
        }
    }

    /// Asks once.
    private func isUnreachable() async -> Bool {
        do {
            providers = try await request()
            hasAnswer = true
            return false
        } catch {
            // The request ends in the background, and it begins anew after it.
            guard !Task.isCancelled else { return false }
            providers = providers ?? []
            return [.network, .localNetworkDenied].contains(error as? Failure)
        }
    }
}
