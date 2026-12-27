import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ActivityBoardTests {
    private let service = StubActivity()

    private func inventory(hiding sections: Set<InventorySection>) -> Inventory {
        Inventory(
            id: "home", slug: "home", name: "home", icon: "", description: "", currency: "EUR", role: .owner,
            hiddenSections: sections, isMigrating: false
        )
    }

    private func list(
        _ part: Activity = .loans, _ filter: String = "open", missed: @escaping (Failure) -> Void = { _ in }
    ) -> ActivityList {
        ActivityList(part, filter: filter, in: .sample("home"), service: service, missed: missed)
    }

    private func ids(_ list: ActivityList) -> [String]? { list.entries?.map(\.id) }

    // MARK: - The parts

    @Test
    func aPartThatTheInventoryHidesGivesWayToTheFirstOne() async throws {
        let workspace = try await Workspace.sample()
        let board = ActivityBoard(in: workspace, service: service)
        #expect(board.part == .upcoming)
        #expect(board.filter == "30")
        board.part = .loans
        board.filter = "overdue"

        workspace.update(inventory(hiding: [.loans]), among: [])
        #expect(board.parts == [.upcoming, .maintenance, .warranties])
        #expect((board.part, board.filter) == (.upcoming, "30"))
        #expect(board.list.part == .upcoming)

        workspace.update(inventory(hiding: Set(InventorySection.allCases)), among: [])
        #expect(board.parts == [.loans])
        #expect((board.list.part, board.list.filter) == (.loans, "overdue"))
    }

    @Test
    func theBoardIsTheSameAfterANewStart() async throws {
        let workspace = try await Workspace.sample()
        let board = ActivityBoard(in: workspace, service: service)
        board.part = .services
        board.filter = "completed"

        let next = ActivityBoard(in: workspace, kept: board.kept, service: service)

        #expect((next.part, next.filter) == (.services, "completed"))
        for kept in ["", "services returned", "something 30", "maintenance "] {
            let board = ActivityBoard(in: workspace, kept: kept, service: service)
            #expect(board.part.filters.contains(board.filter), "\(kept)")
        }
    }

    @Test
    func aListThatThePersonHasSeenKeepsItsEntries() async throws {
        service.pages = [["1"]]
        let board = ActivityBoard(in: try await Workspace.sample(), service: service)
        let first = board.list
        await first.finish(0)

        board.filter = "90"
        #expect(board.list.entries == nil)
        board.filter = "30"

        #expect(board.list === first)
        #expect(ids(board.list) == ["1"])
    }

    // MARK: - The pages

    @Test
    func eachPageFollowsTheLastOne() async throws {
        service.pages = [["5", "4"], ["4", "3"], ["2"]]
        let list = list()

        await list.finish(0)
        #expect(ids(list) == ["5", "4"])
        await list.loadMore()
        // A new entry has moved one to the next page.
        #expect(ids(list) == ["5", "4", "3"])
        await list.loadMore()
        await list.loadMore()
        #expect(ids(list) == ["5", "4", "3", "2"])
        #expect(!list.hasMore)
        #expect(service.asked == [1, 2, 3])

        // It stays as long when it loads again.
        service.pages = [["6", "5"], ["4", "3"], ["2", "1"], ["0"]]
        await list.finish(1)
        #expect(ids(list) == ["6", "5", "4", "3", "2", "1"])
        #expect(list.hasMore)
    }

    @Test
    func aListLoadsOnceForAVersion() async throws {
        service.pages = [["1"]]
        let list = list()

        list.load(3)
        await list.finish(3)
        await list.finish(3)

        #expect(service.asked == [1])
    }

    @Test
    func aLoadThatIsOvertakenChangesNothing() async throws {
        service.pages = [["2", "1"]]
        let list = list()
        let hold = service.holdNext()
        list.load(0)
        try await wait { service.asked.count == 1 }
        service.pages = [["3", "2"], ["1"]]

        await list.finish(1)
        hold.end()

        #expect(ids(list) == ["3", "2"])
        await list.loadMore()
        #expect(ids(list) == ["3", "2", "1"])
    }

    @Test
    func aPageOfTheOldListDoesNotJoinTheNewOne() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        let list = list()
        await list.finish(0)
        let hold = service.holdNext()
        let slow = Task { await list.loadMore() }
        try await wait { service.asked.count == 2 }
        service.pages = [["7", "6"], ["5", "4"]]

        await list.finish(1)
        hold.end()
        await slow.value

        #expect(ids(list) == ["7", "6"])
    }

    @Test
    func aFailureKeepsWhatIsThereAndIsReported() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        var missed: [Failure] = []
        let list = list { missed.append($0) }
        await list.finish(0)

        service.failure = .network
        await list.loadMore()
        #expect(list.nextFailure == .network)
        #expect(list.failure == nil)
        await list.finish(1)
        #expect(list.nextFailure == nil)
        #expect(list.failure == .network)
        #expect(ids(list) == ["4", "3"])
        #expect(missed == [.network, .network])

        // The same version loads again after a failure.
        service.failure = nil
        await list.finish(1)
        #expect(list.failure == nil)
    }

    // MARK: - The order

    @Test
    func whatIsDueFirstIsAtTheTop() async throws {
        service.days = ["a": "2027-01-09", "c": "2026-12-01", "d": "2027-01-09"]
        service.pages = [["a", "b", "c", "d"]]

        for part in [Activity.loans, .services] {
            let list = list(part)
            await list.finish(0)
            #expect(ids(list) == ["c", "a", "d", "b"])
        }
        // What has ended stays as the server sorts it.
        let returned = list(.loans, "returned")
        await returned.finish(0)
        #expect(ids(returned) == ["a", "b", "c", "d"])
    }

    /// With a part of the list on the device, the order would change under the finger of the person.
    @Test
    func aLongListKeepsTheOrderOfTheServer() async throws {
        service.days = ["a": "2027-01-09", "b": "2026-12-01", "c": "2026-11-01"]
        service.pages = [["a", "b"], ["c"]]
        let list = list()

        await list.finish(0)
        #expect(ids(list) == ["a", "b"])
        await list.loadMore()
        #expect(ids(list) == ["a", "b", "c"])
        await list.finish(1)
        #expect(ids(list) == ["a", "b", "c"])
    }
}

/// A server with one list of loans, by their ids.
nonisolated private final class StubActivity: ActivityService {
    private struct State {
        var pages: [[String]] = [[]]
        var days: [String: String] = [:]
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
    /// When the loans are due.
    var days: [String: String] {
        get { state.withLock { $0.days } }
        set { state.withLock { $0.days = newValue } }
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

    func entries(
        of part: Activity, _ filter: String, in inventory: Inventory, page: Int
    ) async throws -> Page<ActivityEntry> {
        let now = state.withLock { state in
            state.asked.append(page)
            defer { state.wait = nil }
            return state
        }
        await now.wait?()
        if let failure = now.failure { throw failure }
        let entries = try now.pages[page - 1].map { id in
            try ActivityEntry(
                .loans, ["id": .text(id), "commodity_id": "1", "due_back_at": .text(now.days[id] ?? "")]
            )
        }
        return Page(entries: entries, hasMore: page < now.pages.count)
    }
}
