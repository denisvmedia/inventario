import Testing

@testable import InventarioCore

// The UI tests use the stub server, too. They have neither the core nor Swift Testing, so what needs these is here.

extension StubServer {
    /// The request with this number, which has arrived already.
    func sent(_ index: Int, sourceLocation: SourceLocation = #_sourceLocation) throws -> Request {
        let requests = requests
        return try #require(requests.indices.contains(index) ? requests[index] : nil, sourceLocation: sourceLocation)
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
