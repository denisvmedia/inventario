import InventarioCore
import Testing

@testable import InventarioAdminApp

struct OfficePagerTests {
    private func page(_ ids: [String], more: Bool = false) throws -> Page<OfficeRow> {
        let rows = try ids.map { try OfficeRow(["id": .text($0)]) }
        return Page(entries: rows, hasMore: more)
    }

    @Test
    func anEditRefreshesAllVisiblePagesAndKeepsThemWhenItFails() async {
        let pager = OfficePager()
        let query = OfficePager.Query(list: .tenants)
        await pager.load(query) { _ in try page(["a", "b"], more: true) }
        await pager.load(query, next: true) { _ in try page(["b", "c"]) }
        #expect(pager.entries.map(\.id) == ["a", "b", "c"])
        #expect(!pager.more && pager.pages == 2)
        await pager.load(query) { number in
            if number == 2 { throw Failure.network }
            return try page(["b", "c"], more: true)
        }
        #expect(pager.failure == .network)
        #expect(pager.entries.map(\.id) == ["a", "b", "c"])
        await pager.load(query) { number in
            try number == 1 ? page(["b", "c"], more: true) : page(["d"])
        }
        #expect(pager.failure == nil)
        #expect(pager.entries.map(\.id) == ["b", "c", "d"])
    }

    @Test
    func aWholePageOfExistingMembersStillLeavesTheNextPage() async {
        let pager = OfficePager()
        let query = OfficePager.Query(list: .users("t1"), excluding: ["a", "b"])
        await pager.load(query) { _ in try page(["a", "b"], more: true) }
        #expect(pager.entries.isEmpty && pager.more)
        await pager.load(query, next: true) { _ in try page(["c"]) }
        #expect(pager.entries.map(\.id) == ["c"])
    }

    @Test
    func aLateAnswerCannotReplaceTheNextFilter() async {
        let pager = OfficePager()
        await pager.load(.init(list: .jobs("a"))) { _ in
            await pager.load(.init(list: .jobs("b"))) { _ in try page(["new"]) }
            return try page(["stale"])
        }
        #expect(!pager.busy)
        #expect(pager.entries.map(\.id) == ["new"])
    }
}
