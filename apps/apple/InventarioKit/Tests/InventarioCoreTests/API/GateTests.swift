import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct GateTests {
    @Test
    func theNextOneEntersWhenSomebodyLeaves() async throws {
        let gate = Gate(limit: 1)
        #expect(await gate.enter())
        let next = Task { await gate.enter() }
        try await gate.hasLine(longerThan: 0)

        await gate.leave()

        #expect(await next.value)
        #expect(await gate.line == 0)
    }

    @Test
    func aCanceledTaskGivesItsPlaceUp() async throws {
        let gate = Gate(limit: 1)
        #expect(await gate.enter())
        let canceled = Task { await gate.enter() }
        try await gate.hasLine(longerThan: 0)
        let next = Task { await gate.enter() }
        try await gate.hasLine(longerThan: 1)

        canceled.cancel()

        #expect(await !canceled.value)
        await gate.leave()
        #expect(await next.value)
    }
}

extension Gate {
    fileprivate func hasLine(longerThan length: Int) async throws {
        while line <= length {
            try Task.checkCancellation()
            await Task.yield()
        }
    }
}
