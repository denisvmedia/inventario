import InventarioCore
import Observation

/// What an item list asks the server for.
protocol ItemService: Sendable {
    func items(
        of inventory: Inventory, _ query: CatalogQuery, page: Int, size: Int
    ) async throws -> Page<ListedItem>
    func activity(of items: [ListedItem.ID], in inventory: Inventory) async throws -> [ListedItem.ID: ItemActivity]
}

extension Connection: ItemService {}

/// The items that a query has found so far. It outlives the views of the list, so a way back shows the list as it was.
@Observable
final class Catalog {
    /// Nil before the first answer.
    private(set) var rows: [ListedItem]?
    /// How many items the query finds.
    private(set) var total: Int?
    private(set) var hasMore = false
    private(set) var isLoading = false
    private(set) var failure: Failure?
    /// Why the next page is missing. The rows before it stay.
    private(set) var nextFailure: Failure?
    /// The loans and services of the rows. Without them the list is complete, too.
    private(set) var activity: [ListedItem.ID: ItemActivity] = [:]
    /// How many items the same query finds in the archive.
    private(set) var archived = 0
    /// The query that the rows belong to.
    private(set) var query: CatalogQuery?
    /// The last query that the server was asked for, and how many of its pages. The answer can still be on its way, or
    /// have failed.
    @ObservationIgnored private(set) var asked: (query: CatalogQuery, pages: Int)?

    /// When one of these rows comes into sight, the next page is due.
    @ObservationIgnored private(set) var tail: Set<ListedItem.ID> = []
    /// How many pages are loaded.
    @ObservationIgnored private(set) var pages = 1
    /// Counts the loads. Whatever an earlier one still does is out of date.
    @ObservationIgnored private var turn = 0
    /// The turn whose next page is on its way.
    @ObservationIgnored private var turnOfMore: Int?
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any ItemService

    /// How many rows before the end the next page is asked for.
    private static let margin = 10
    /// A long list that loads again asks for this many of its pages at once.
    static let bundle = 3

    /// `pages` is how much of the list was there before the app has left the memory.
    init(_ inventory: Inventory, service: any ItemService, pages: Int = 1) {
        self.inventory = inventory
        self.service = service
        self.pages = pages
    }

    /// How many pages of `query` belong on the screen: as many as there were, and one of a query that is new.
    func pages(of query: CatalogQuery) -> Int {
        if query == self.query { return pages }
        guard let asked else { return pages }
        return query == asked.query ? asked.pages : 1
    }

    /// Loads a query from its start, and the same query as far as it was. The rows stay until the new ones are there.
    func load(_ next: CatalogQuery) async {
        let count = pages(of: next)
        asked = (next, count)
        turn += 1
        let own = turn
        isLoading = true
        failure = nil
        nextFailure = nil
        let isLoaded = await loadRows(next, pages: count, turn: own)
        // A canceled load ends after the one that has taken its place began.
        guard own == turn else { return }
        isLoading = false
        guard isLoaded, let rows else { return }
        async let archive: Void = countArchive(of: next, turn: own)
        async let activity: Void = loadActivity(of: rows, turn: own)
        _ = await (archive, activity)
    }

    /// Whether the rows are those of `next` now.
    private func loadRows(_ next: CatalogQuery, pages count: Int, turn own: Int) async -> Bool {
        let size = count > 1 ? Self.bundle : 1
        do {
            var fresh: [ListedItem] = []
            var number = 0
            var page: Page<ListedItem>
            repeat {
                number += 1
                page = try await service.items(
                    of: inventory, next, page: number, size: size * PageSize.scrolled
                )
                guard own == turn else { return false }
                fresh += page.entries
            } while page.hasMore && number * size < count
            pages = number * size
            query = next
            show(fresh, page)
            return true
        } catch {
            if own == turn { failure = error as? Failure }
            return false
        }
    }

    /// Loads the next page, if there is one and nothing else is on its way. False when there are no new rows.
    func loadMore() async -> Bool {
        let own = turn
        guard let query, !isLoading, turnOfMore != own, hasMore else { return false }
        turnOfMore = own
        defer { if turnOfMore == own { turnOfMore = nil } }
        nextFailure = nil
        do {
            // The rows that a page brings can end the task that asked for the next one, and nobody would ask again.
            let work = Task { [service, inventory, number = pages + 1] in
                try await service.items(of: inventory, query, page: number, size: PageSize.scrolled)
            }
            let page = try await work.value
            guard own == turn else { return false }
            pages += 1
            show((rows ?? []) + page.entries, page)
            Task { await loadActivity(of: page.entries, turn: own) }
            return true
        } catch {
            if own == turn { nextFailure = error as? Failure }
            return false
        }
    }

    /// An item can move to another page between two requests, and then it comes twice.
    private func show(_ found: [ListedItem], _ page: Page<ListedItem>) {
        var known: Set<ListedItem.ID> = []
        let rows = found.filter { known.insert($0.id).inserted }
        tail = page.hasMore ? Set(rows.suffix(Self.margin).map(\.id)) : []
        if rows != self.rows { self.rows = rows }
        hasMore = page.hasMore
        total = page.total
    }

    /// A count that fails leaves the archive in the filters.
    private func countArchive(of query: CatalogQuery, turn own: Int) async {
        var found = 0
        if let archive = query.archive {
            found = (try? await service.items(of: inventory, archive, page: 1, size: 1).total) ?? 0
        }
        if own == turn { archived = found }
    }

    /// The answer names each of the `rows`. What another page has got in the meantime stays.
    private func loadActivity(of rows: [ListedItem], turn own: Int) async {
        var found: [ListedItem.ID: ItemActivity] = [:]
        for start in stride(from: 0, to: rows.count, by: PageSize.scrolled) {
            let ids = rows[start..<min(start + PageSize.scrolled, rows.count)].map(\.id)
            guard let part = try? await service.activity(of: ids, in: inventory), own == turn else { return }
            found.merge(part) { $1 }
        }
        let next = activity.merging(found) { $1 }
        if next != activity { activity = next }
    }
}
