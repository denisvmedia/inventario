import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ItemActsTests {
    private let writer = StubItemWriter()
    private let banners = Banners()

    private func acts() async throws -> (acts: ItemActs, workspace: Workspace) {
        let workspace = try await Workspace.sample()
        return (ItemActs("1", in: workspace, banners: banners, service: writer), workspace)
    }

    private func told(_ text: LocalizedStringResource) -> Bool { banners.current?.text.key == text.key }

    @Test
    func anotherStatusLoadsThePageAgain() async throws {
        let (acts, workspace) = try await acts()
        let item = try Item.sample()
        let version = workspace.version

        try await acts.change(StatusChange(of: item, today: .today()), of: item)

        #expect(writer.calls == ["change 1 revision 3"])
        #expect(workspace.version == version + 1)
    }

    /// The form stays with its conflict, and the page behind it shows what the other person has changed.
    @Test
    func aConflictLoadsThePageAgainAndIsTold() async throws {
        let (acts, workspace) = try await acts()
        let item = try Item.sample()
        writer.failure = .conflict
        let version = workspace.version

        await #expect(throws: Failure.conflict) {
            try await acts.change(StatusChange(of: item, today: .today()), of: item)
        }
        #expect(workspace.version == version + 1)

        writer.failure = .network
        await #expect(throws: Failure.network) {
            try await acts.change(StatusChange(of: item, today: .today()), of: item)
        }
        #expect(workspace.version == version + 1)
    }

    @Test
    func anItemInTrashLeavesItsPage() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version

        await confirmation { left in
            acts.moveToTrash { left() }
            await settle(acts.trash)
        }

        #expect(writer.calls == ["trash 1"])
        #expect(acts.isTrashed)
        #expect(told(.Item.movedToTrash))
        // The lists behind the page load again, and the page itself does not.
        #expect(workspace.version == version + 1)
    }

    @Test
    func anItemThatIsAlreadyInTrashLeavesItsPage() async throws {
        let (acts, _) = try await acts()
        writer.failure = .missing

        await confirmation { left in
            acts.moveToTrash { left() }
            await settle(acts.trash)
        }

        #expect(acts.isTrashed)
        #expect(acts.trash.failure == nil)
    }

    @Test
    func anItemThatCannotGoToTrashStays() async throws {
        let (acts, workspace) = try await acts()
        writer.failure = .network
        let version = workspace.version

        acts.moveToTrash { Issue.record("The page is left") }
        await settle(acts.trash)

        #expect(told(Failure.network.text))
        #expect(!acts.isTrashed)
        #expect(workspace.version == version)
    }

    /// The person can leave the page before the answer comes.
    @Test
    func aFailureIsToldWhenNobodyLooks() async throws {
        writer.failure = .server
        let link = try LinkedDocument.sample()
        let all: [(ItemActs) -> Void] = [{ $0.markReviewed() }, { $0.moveToTrash() }, { $0.remove(link) }]

        for act in all {
            act(try await acts().acts)
            try await wait { banners.current != nil }

            #expect(told(Failure.server.text))
            if let shown = banners.current { banners.hide(shown.id) }
        }
        #expect(writer.calls == ["review 1", "trash 1", "remove d1 from 1"])
    }

    @Test
    func aLinkThatIsAlreadyGoneLoadsThePageAgain() async throws {
        let (acts, workspace) = try await acts()
        writer.failure = .missing
        let version = workspace.version

        acts.remove(try .sample())
        await settle(acts.removal)

        #expect(workspace.version == version + 1)
        #expect(banners.current == nil)
    }

    @Test
    func aLinkGoesAwayAndAReviewIsDone() async throws {
        let (acts, workspace) = try await acts()
        let version = workspace.version

        try await acts.link("https://papers.example/1", title: "Receipt")
        acts.remove(try LinkedDocument.sample())
        await settle(acts.removal)
        acts.markReviewed()
        await settle(acts.review)

        #expect(writer.calls == ["link https://papers.example/1 Receipt to 1", "remove d1 from 1", "review 1"])
        #expect(workspace.version == version + 3)
    }

    private func settle(_ submission: Submission) async {
        while submission.isBusy { await Task.yield() }
    }
}

extension LinkedDocument {
    static func sample() throws -> LinkedDocument {
        try LinkedDocument(["id": "d1", "attributes": ["url": "https://papers.example/1", "title": "Receipt"]])
    }
}

/// Writes down what the page changes.
nonisolated final class StubItemWriter: ItemWriting {
    private struct State {
        var calls: [String] = []
        var failure: Failure?
    }

    private let state = Mutex(State())

    var calls: [String] { state.withLock { $0.calls } }
    var failure: Failure? {
        get { state.withLock { $0.failure } }
        set { state.withLock { $0.failure = newValue } }
    }

    private func note(_ call: String) throws {
        try state.withLock {
            $0.calls.append(call)
            if let failure = $0.failure { throw failure }
        }
    }

    func change(_ change: StatusChange, of item: Item, in inventory: Inventory) async throws {
        try note("change \(item.id) revision \(item.revision.map(String.init) ?? "none")")
    }

    func markReviewed(_ item: Item.ID, in inventory: Inventory) async throws { try note("review \(item)") }

    func moveToTrash(_ item: Item.ID, in inventory: Inventory) async throws { try note("trash \(item)") }

    func linkDocument(_ address: String, title: String, to item: Item.ID, in inventory: Inventory) async throws {
        try note("link \(address) \(title) to \(item)")
    }

    func removeDocument(_ document: LinkedDocument.ID, from item: Item.ID, in inventory: Inventory) async throws {
        try note("remove \(document) from \(item)")
    }
}
