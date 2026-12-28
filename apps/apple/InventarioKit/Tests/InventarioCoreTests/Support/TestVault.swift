import Foundation
import Synchronization
import Testing

@testable import InventarioCore

final class TestVault: Vault {
    enum Condition {
        case open
        /// The device was not unlocked yet. Nobody needs a key to delete an item.
        case locked
        /// There is no room for anything new.
        case full
        case broken
    }

    private let state = Mutex<(items: [String: Data], condition: Condition)>(([:], .open))

    var names: [String] { state.withLock { $0.items.keys.sorted() } }

    func text(_ name: String) throws -> String {
        try #require(state.withLock { $0.items[name] }.flatMap { String(bytes: $0, encoding: .utf8) })
    }

    func set(_ condition: Condition) {
        state.withLock { $0.condition = condition }
    }

    private func use<Result: Sendable>(
        in conditions: Set<Condition>, _ body: (inout [String: Data]) -> Result
    ) throws(Failure) -> Result {
        let result = state.withLock { conditions.contains($0.condition) ? body(&$0.items) : nil }
        guard let result else { throw .storage }
        return result
    }

    func read(_ name: String) throws(Failure) -> Data? { try use(in: [.open, .full]) { $0[name] } }
    func write(_ data: Data, as name: String) throws(Failure) { try use(in: [.open]) { $0[name] = data } }
    func delete(_ name: String) throws(Failure) { try use(in: [.open, .locked, .full]) { $0[name] = nil } }
    func clear() throws(Failure) { try use(in: [.open, .locked, .full]) { $0 = [:] } }
}
