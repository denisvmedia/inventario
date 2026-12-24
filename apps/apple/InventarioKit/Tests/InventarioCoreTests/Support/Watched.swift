import Foundation
import Synchronization
import Testing

@testable import InventarioCore

/// A value that a test can wait for. A wait ends with an error when the time limit of the test cancels it.
final class Watched<Value: Sendable>: Sendable {
    private struct Watcher {
        let isMet: @Sendable (Value) -> Bool
        let continuation: CheckedContinuation<Value, any Error>
    }

    private struct State {
        var value: Value
        var watchers: [UUID: Watcher] = [:]
    }

    private let state: Mutex<State>

    init(_ value: Value) {
        state = Mutex(State(value: value))
    }

    var value: Value { state.withLock { $0.value } }

    func change<Result: Sendable>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        let (result, value, met) = try state.withLock { state in
            let result = try body(&state.value)
            let value = state.value
            let met = state.watchers.filter { $0.value.isMet(value) }
            met.keys.forEach { state.watchers[$0] = nil }
            return (result, value, met.values.map(\.continuation))
        }
        met.forEach { $0.resume(returning: value) }
        return result
    }

    /// The value, as soon as it is as the caller needs it.
    @discardableResult
    func first(where isMet: @escaping @Sendable (Value) -> Bool) async throws -> Value {
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let result: Result<Value, any Error>? = state.withLock { state in
                    if isMet(state.value) { return .success(state.value) }
                    if Task.isCancelled { return .failure(CancellationError()) }
                    state.watchers[id] = Watcher(isMet: isMet, continuation: continuation)
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: {
            let watcher = state.withLock { $0.watchers.removeValue(forKey: id) }
            watcher?.continuation.resume(throwing: CancellationError())
        }
    }
}

/// Holds something up until a test opens it.
final class Latch: Sendable {
    private let isOpen = Watched(false)

    func open() { isOpen.change { $0 = true } }
    func wait() async { _ = try? await isOpen.first { $0 } }
}

extension Task {
    /// The value of a task that a test has started. The time limit of the test cancels the task and does not wait for
    /// it, because a broken task may never end.
    var limitedValue: Success {
        get async throws {
            let end = Watched<Result<Success, Failure>?>(nil)
            Task<Void, Never> {
                let result = await self.result
                end.change { $0 = result }
            }
            return try await withTaskCancellationHandler {
                try #require(try await end.first { $0 != nil }).get()
            } onCancel: {
                cancel()
            }
        }
    }
}

extension Gate {
    /// Waits until more than `length` tasks wait for their turn.
    func hasLine(longerThan length: Int) async throws {
        while line <= length {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}
