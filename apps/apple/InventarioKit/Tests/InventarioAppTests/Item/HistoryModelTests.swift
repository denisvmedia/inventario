import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(1)))
struct HistoryModelTests {
    private let service = StubHistory()

    private func model(missed: @escaping (Failure) -> Void = { _ in }) -> HistoryModel {
        HistoryModel("1", in: .sample("home"), service: service, missed: missed)
    }

    @Test
    func eachPageFollowsTheLastOne() async throws {
        service.pages = [["5", "4"], ["4", "3"], ["2"]]
        let model = model()

        await model.load(0)
        #expect(model.events?.map(\.id) == ["5", "4"])
        await model.loadMore()
        // A new change has moved one to the next page.
        #expect(model.events?.map(\.id) == ["5", "4", "3"])
        await model.loadMore()
        await model.loadMore()

        #expect(model.events?.map(\.id) == ["5", "4", "3", "2"])
        #expect(!model.hasMore)
        #expect(service.asked == [1, 2, 3])
    }

    @Test
    func aLongHistoryStaysLongWhenItLoadsAgain() async throws {
        service.pages = [["5", "4"], ["3", "2"], ["1"]]
        let model = model()
        await model.load(0)
        await model.loadMore()
        service.pages = [["6", "5"], ["4", "3"], ["2", "1"]]

        await model.load(1)

        #expect(model.events?.map(\.id) == ["6", "5", "4", "3"])
        await model.loadMore()
        #expect(model.events?.map(\.id) == ["6", "5", "4", "3", "2", "1"])
    }

    @Test
    func aLoadThatIsOvertakenChangesNothing() async throws {
        service.pages = [["2", "1"]]
        let model = model()
        let hold = service.holdNext()
        let slow = Task { await model.load(0) }
        try await wait { service.asked.count == 1 }
        service.pages = [["3", "2"], ["1"]]

        await model.load(1)
        hold.end()
        await slow.value

        #expect(model.events?.map(\.id) == ["3", "2"])
        await model.finish(1)
        await model.loadMore()
        #expect(model.events?.map(\.id) == ["3", "2", "1"])
    }

    @Test
    func aPageOfTheOldHistoryDoesNotJoinTheNewOne() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        let model = model()
        await model.load(0)
        let hold = service.holdNext()
        let slow = Task { await model.loadMore() }
        try await wait { service.asked.count == 2 }
        service.pages = [["7", "6"], ["5", "4"], ["3", "2"], ["1"]]

        await model.load(1)
        hold.end()
        await slow.value

        #expect(model.events?.map(\.id) == ["7", "6"])
        #expect(model.hasMore)
    }

    /// The last row comes into sight only once.
    @Test
    func theEndOfTheListDuringALoadIsNotForgotten() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        let model = model()
        await model.load(0)
        let hold = service.holdNext()
        let load = Task { await model.load(1) }
        try await wait { service.asked.count == 2 }

        await model.loadMore()
        hold.end()
        await load.value

        #expect(model.events?.map(\.id) == ["4", "3", "2", "1"])
    }

    @Test
    func aFailureKeepsWhatIsThereAndIsReported() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        var missed: [Failure] = []
        let model = model { missed.append($0) }
        await model.load(0)

        service.failure = .network
        await model.loadMore()
        #expect(model.nextFailure == .network)
        #expect(model.failure == nil)
        await model.load(1)
        #expect(model.nextFailure == nil)
        #expect(model.failure == .network)
        #expect(model.events?.map(\.id) == ["4", "3"])
        #expect(missed == [.network, .network])

        // The same version loads again after a failure.
        service.failure = nil
        await model.load(1)
        await model.loadMore()
        #expect(model.failure == nil)
        #expect(model.events?.map(\.id) == ["4", "3", "2", "1"])
    }
}

/// A server with the history of one item, by the ids of the changes.
nonisolated private final class StubHistory: HistoryService {
    private struct State {
        var pages: [[String]] = []
        var failure: Failure?
        var asked: [Int] = []
        /// Run before the next answer.
        var wait: (@Sendable () async -> Void)?
    }

    private let state = Mutex(State())

    var pages: [[String]] {
        get { state.withLock { $0.pages } }
        set { state.withLock { $0.pages = newValue } }
    }
    var failure: Failure? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }
    /// The numbers of the pages that somebody has asked for.
    var asked: [Int] { state.withLock { $0.asked } }

    /// The next answer is made at once and waits until the test ends the hold.
    func holdNext() -> Hold {
        let hold = Hold()
        state.withLock { [wait = hold.wait] in $0.wait = wait }
        return hold
    }

    func history(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<ItemEvent> {
        let now = state.withLock { state in
            state.asked.append(page)
            defer { state.wait = nil }
            return state
        }
        await now.wait?()
        if let failure = now.failure { throw failure }
        let events = try now.pages[page - 1].map { try ItemEvent(["id": .text($0), "kind": "created"]) }
        return Page(entries: events, hasMore: page < now.pages.count)
    }
}
