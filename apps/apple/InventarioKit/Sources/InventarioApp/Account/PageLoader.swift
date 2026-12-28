import InventarioCore
import Observation

/// What a page of the account shows, and why it is missing.
@Observable
final class PageLoader<Value: Sendable> {
    /// The last answer. It stays when a later request fails.
    private(set) var value: Value?
    private(set) var failure: Failure?
    @ObservationIgnored private let request: () async throws -> Value
    /// Counts the requests. An answer that a later one has overtaken could lack what the person has just changed.
    @ObservationIgnored private var number = 0

    init(_ request: @escaping () async throws -> Value) {
        self.request = request
    }

    func load() async {
        number += 1
        let start = number
        do {
            let new = try await request()
            if start == number { (value, failure) = (new, nil) }
        } catch {
            if start == number, let failure = error as? Failure { self.failure = failure }
        }
    }

    /// A mutation has invalidated the actions in the old answer. Even a failed reload must not restore them.
    func invalidate() {
        number += 1
        (value, failure) = (nil, nil)
    }

    /// Takes over what the server has said after a change. A request from before it no longer counts.
    func take(_ new: Value) {
        number += 1
        (value, failure) = (new, nil)
    }
}
