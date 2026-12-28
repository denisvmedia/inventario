import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct InboxBoardTests {
    private let service = StubInbox()
    private let banners = Banners()

    private func names(_ board: InboxBoard) -> [String]? { board.entries(of: board.list)?.map(\.title) }

    // MARK: - The filters

    @Test
    func theFilterIsTheSameAfterANewStart() async throws {
        let workspace = try await Workspace.sample()
        let board = InboxBoard(in: workspace, banners: nil, service: service)
        #expect(board.reason == .all)
        board.reason = .itemDraft

        #expect(InboxBoard(in: workspace, kept: board.kept, banners: nil, service: service).reason == .itemDraft)
        #expect(InboxBoard(in: workspace, kept: "something", banners: nil, service: service).reason == .all)
    }

    @Test
    func eachFilterHasItsListAndKeepsItsEntries() async throws {
        service.pages = [["one"]]
        let board = InboxBoard(in: try await Workspace.sample(), banners: nil, service: service)
        let first = board.list
        await first.finish(0)

        board.reason = .intake
        #expect(names(board) == nil)
        await board.list.finish(0)
        #expect(service.asked == ["all 1", "intake 1"])
        board.reason = .all

        #expect(board.list === first)
        #expect(names(board) == ["one"])
    }

    // MARK: - The pages

    @Test
    func anEntryThatHasMovedToTheNextPageComesOnce() async throws {
        service.pages = [["5", "4"], ["4", "3"], ["2"]]
        let list = InboxList(.all, in: try await Workspace.sample(), service: service)

        await list.finish(0)
        await list.loadMore()
        await list.loadMore()
        await list.loadMore()
        #expect(list.entries?.map(\.title) == ["5", "4", "3", "2"])
        #expect(!list.hasMore)
        #expect(service.asked == ["all 1", "all 2", "all 3"])

        // It stays as long when it loads again.
        service.pages = [["6", "5"], ["4", "3"], ["2", "1"], ["0"]]
        await list.finish(1)
        #expect(list.entries?.map(\.title) == ["6", "5", "4", "3", "2", "1"])
        #expect(list.hasMore)
    }

    @Test
    func aLoadThatIsOvertakenChangesNothing() async throws {
        service.pages = [["2", "1"]]
        let list = InboxList(.all, in: try await Workspace.sample(), service: service)
        let hold = service.holdNext()
        list.load(0)
        try await wait { service.asked.count == 1 }
        service.pages = [["3", "2"], ["1"]]

        await list.finish(1)
        hold.end()

        #expect(list.entries?.map(\.title) == ["3", "2"])
        await list.loadMore()
        #expect(list.entries?.map(\.title) == ["3", "2", "1"])
    }

    @Test
    func aFailureKeepsWhatIsThere() async throws {
        service.pages = [["4", "3"], ["2", "1"]]
        let workspace = try await Workspace.sample()
        let list = InboxList(.all, in: workspace, service: service)
        await list.finish(0)

        service.failure = .network
        await list.loadMore()
        #expect(list.nextFailure == .network)
        #expect(workspace.isWaitingForNetwork)
        await list.finish(1)
        #expect(list.failure == .network)
        #expect(list.entries?.map(\.title) == ["4", "3"])

        // The same version loads again after a failure.
        service.failure = nil
        await list.finish(1)
        #expect(list.failure == nil)
    }

    // MARK: - The badge

    @Test
    func theBadgeHasTheNumberOfTheWholeList() async throws {
        service.pages = [["3", "2"], ["1"]]
        let workspace = try await Workspace.sample()
        let board = InboxBoard(in: workspace, banners: nil, service: service)

        await board.list.finish(0)
        #expect(workspace.inboxCount == 3)

        // The number of a filter is not the one of the tab.
        service.pages = [["1"]]
        board.reason = .draft
        await board.list.finish(0)
        #expect(workspace.inboxCount == 3)
    }

    // MARK: - Discarding a draft

    @Test
    func aDiscardedDraftGoesAwayBeforeTheServerAnswers() async throws {
        service.pages = [["Drill", "Hammer"]]
        let workspace = try await Workspace.sample()
        let board = InboxBoard(in: workspace, banners: banners, service: service)
        await board.list.finish(0)
        let hold = service.holdNext()

        board.discard(try #require(board.list.entries?.first))
        #expect(names(board) == ["Hammer"])
        try await wait { service.discarded == ["Drill"] }
        #expect(workspace.version == 0)

        // A second tap does nothing.
        board.discard(try #require(board.list.entries?.first))
        hold.end()
        // The badge and every list load again then.
        try await wait { workspace.version == 1 }
        #expect(service.discarded == ["Drill"])
        #expect(names(board) == ["Hammer"])
        #expect(banners.current == nil)
    }

    @Test
    func aDraftThatTheServerKeepsComesBackWithTheReason() async throws {
        service.pages = [["Drill"]]
        let workspace = try await Workspace.sample()
        let board = InboxBoard(in: workspace, banners: banners, service: service)
        await board.list.finish(0)
        service.failure = .network

        board.discard(try #require(board.list.entries?.first))
        #expect(names(board) == [])
        try await wait { banners.current != nil }

        #expect(names(board) == ["Drill"])
        #expect(banners.current?.text.key == Failure.network.text.key)
        #expect(workspace.version == 0)
    }

    /// Somebody has made an item of it, so the list is old.
    @Test
    func aDraftThatIsAnItemNowLoadsTheListAgain() async throws {
        service.pages = [["Drill"]]
        let workspace = try await Workspace.sample()
        let board = InboxBoard(in: workspace, banners: banners, service: service)
        await board.list.finish(0)
        service.failure = .conflict

        board.discard(try #require(board.list.entries?.first))
        try await wait { workspace.version == 1 }

        #expect(banners.current?.text.key == Failure.conflict.text.key)
    }

    // MARK: - The rows

    @Test(arguments: [
        ("draft", "Drill", "Drill, Draft", "doc.text"), ("draft", " ", "Untitled draft, Draft", "doc.text"),
        ("commodity", "Fridge", "Fridge, Needs review", "refrigerator"),
        ("intake_session", "Receipt", "Receipt, Scanned file", "doc.text.viewfinder"),
        ("something", "New", "New, Needs review", "doc.text")
    ])
    func aRowSaysWhatItIs(kind: String, title: String, spoken: String, symbol: String) throws {
        let entry = try InboxEntry(["kind": .text(kind), "id": "1", "title": .text(title), "item_type": "white_goods"])

        let look = InboxLook(entry, typeSymbol: "refrigerator")

        #expect(look.spoken == spoken)
        #expect(look.symbol == symbol)
    }

    /// The server has no name for them, and "Untitled draft" would be wrong.
    @Test
    func scannedFilesHaveTheMomentAtWhichTheyCame() throws {
        let entry = try InboxEntry(["kind": "intake_session", "id": "1", "updated_at": "2026-12-26T10:15:00Z"])
        let bare = try InboxEntry(["kind": "intake_session", "id": "1"])

        #expect(InboxLook(entry, typeSymbol: "").name == "Scanned file")
        #expect(InboxLook(entry, typeSymbol: "").detail == entry.changed?.moment)
        #expect(InboxLook(entry, typeSymbol: "").detail.contains("2026"))
        #expect(InboxLook(bare, typeSymbol: "").spoken == "Scanned file")
    }
}

/// A server with one Inbox. The entries are drafts, and their titles are their ids.
nonisolated private final class StubInbox: InboxService {
    private struct State {
        var pages: [[String]] = [[]]
        var failure: Failure?
        var asked: [String] = []
        var discarded: [String] = []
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
    /// The filters and the numbers of the pages that somebody has asked for.
    var asked: [String] { state.withLock { $0.asked } }
    var discarded: [String] { state.withLock { $0.discarded } }

    /// The next answer is made at once and waits until the test ends the hold.
    func holdNext() -> Hold {
        let hold = Hold()
        state.withLock { [wait = hold.wait] in $0.wait = wait }
        return hold
    }

    private func answer(_ change: @Sendable (inout State) -> Void) async throws -> State {
        let now = state.withLock { state in
            change(&state)
            defer { state.wait = nil }
            return state
        }
        await now.wait?()
        if let failure = now.failure { throw failure }
        return now
    }

    func inbox(of inventory: Inventory, _ reason: InboxReason, page: Int) async throws -> Page<InboxEntry> {
        let name = reason == .all ? "all" : reason.rawValue
        let pages = try await answer { $0.asked.append("\(name) \(page)") }.pages
        return Page(
            entries: try pages[page - 1].map { try InboxEntry(["kind": "draft", "id": .text($0), "title": .text($0)]) },
            hasMore: page < pages.count, total: Set(pages.joined()).count
        )
    }

    func discard(draft id: ItemDraft.ID, in inventory: Inventory) async throws {
        _ = try await answer { $0.discarded.append(id) }
    }
}
