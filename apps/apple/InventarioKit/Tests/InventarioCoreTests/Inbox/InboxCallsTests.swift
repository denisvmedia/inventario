import Foundation
import Testing

@testable import InventarioCore

/// What the app asks the server for the Inbox.
@Suite(.timeLimit(.minutes(5)))
struct InboxCallsTests {
    private let home = Inventory.sample("home")

    @Test(arguments: [
        (InboxReason.all, ""), (.draft, "&reason=draft"), (.itemDraft, "&reason=item_draft"),
        (.intake, "&reason=intake")
    ])
    func eachFilterIsAReason(reason: InboxReason, query: String) async throws {
        let server = try await StubServer { _ in
            .json(#"{"data": [], "meta": {"entries": 61, "counts": {"total": 70}}}"#)
        }

        let page = try await Connection.sample(server).inbox(of: home, reason, page: 2)

        #expect(server.targets == ["GET /api/v1/g/home/inbox?page=2&per_page=30\(query)"])
        #expect(page.hasMore)
        #expect(page.total == 61)
    }

    @Test
    func eachKindIsRead() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [
                  {"kind": "draft", "id": "1", "title": " Drill ", "reasons": ["draft"],
                   "updated_at": "2026-12-26T10:15:30.123456Z"},
                  {"kind": "commodity", "id": "1", "title": "Fridge", "item_type": "white_goods"},
                  {"kind": "intake_session", "id": "2", "title": ""},
                  {"kind": "something", "id": "3", "title": "New"}
                 ], "meta": {"entries": 4}}
                """
            )
        }

        let page = try await Connection.sample(server).inbox(of: home, .all, page: 1)

        #expect(page.entries.map(\.kind) == [.draft, .item, .scan, nil])
        #expect(page.entries.map(\.title) == ["Drill", "Fridge", "", "New"])
        #expect(page.entries.map(\.record) == ["1", "1", "2", "3"])
        #expect(Set(page.entries.map(\.id)).count == 4)
        #expect(page.entries[1].itemType == "white_goods")
        #expect(page.entries[0].changed == Date(moment: "2026-12-26T10:15:30Z"))
        #expect(!page.hasMore)
    }

    @Test
    func aDraftThatIsGoneIsDiscarded() async throws {
        let server = try await StubServer { _ in .status(404, "{}") }

        try await Connection.sample(server).discard(draft: "d1", in: home)

        #expect(server.targets == ["DELETE /api/v1/g/home/drafts/d1"])
    }

    @Test
    func aDraftThatHasBecomeAnItemStays() async throws {
        let server = try await StubServer { _ in .status(409, "{}") }

        await #expect(throws: Failure.conflict) {
            try await Connection.sample(server).discard(draft: "d1", in: home)
        }
    }
}
