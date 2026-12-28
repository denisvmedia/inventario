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

/// The items that a query has found so far, and what a list says about them.
@Observable
final class Catalog {
    /// The loans and services of the rows. Without them the list is complete, too.
    private(set) var activity: [ListedItem.ID: ItemActivity] = [:]
    /// How many items the same query finds in the archive.
    private(set) var archived = 0
    private let found: Pages<ListedItem, CatalogQuery>
    @ObservationIgnored private let inventory: Inventory
    @ObservationIgnored private let service: any ItemService

    /// A long list that loads again asks for this many of its pages at once.
    static let bundle = 3

    /// `pages` is how much of the list was there before the app has left the memory.
    init(_ inventory: Inventory, service: any ItemService, pages: Int = 1) {
        self.inventory = inventory
        self.service = service
        found = Pages(count: pages, bundle: Self.bundle) {
            try await service.items(of: inventory, $0, page: $1, size: $2)
        }
    }

    var rows: [ListedItem]? { found.rows }
    var total: Int? { found.total }
    var hasMore: Bool { found.hasMore }
    var isLoading: Bool { found.isLoading }
    var failure: Failure? { found.failure }
    var nextFailure: Failure? { found.nextFailure }
    var query: CatalogQuery? { found.query }
    var asked: (query: CatalogQuery, pages: Int)? { found.asked }
    var tail: Set<ListedItem.ID> { found.tail }
    var pages: Int { found.count }

    func pages(of query: CatalogQuery) -> Int { found.pages(of: query) }

    /// Loads a query from its start, and the same query as far as it was. The rows stay until the new ones are there.
    func load(_ next: CatalogQuery) async {
        guard await found.load(next), let rows else { return }
        let own = found.turn
        async let archive: Void = countArchive(of: next, turn: own)
        async let activity: Void = loadActivity(of: rows, turn: own)
        _ = await (archive, activity)
    }

    /// Loads the next page, if there is one and nothing else is on its way. False when there are no new rows.
    func loadMore() async -> Bool {
        guard let new = await found.loadMore() else { return false }
        Task { [own = found.turn] in await loadActivity(of: new, turn: own) }
        return true
    }

    /// A count that fails leaves the archive in the filters.
    private func countArchive(of query: CatalogQuery, turn own: Int) async {
        var found = 0
        if let archive = query.archive {
            found = (try? await service.items(of: inventory, archive, page: 1, size: 1).total) ?? 0
        }
        if own == self.found.turn { archived = found }
    }

    /// The answer names each of the `rows`. What another page has got in the meantime stays.
    private func loadActivity(of rows: [ListedItem], turn own: Int) async {
        var found: [ListedItem.ID: ItemActivity] = [:]
        for start in stride(from: 0, to: rows.count, by: PageSize.scrolled) {
            let ids = rows[start..<min(start + PageSize.scrolled, rows.count)].map(\.id)
            guard let part = try? await service.activity(of: ids, in: inventory),
                own == self.found.turn
            else { return }
            found.merge(part) { $1 }
        }
        let next = activity.merging(found) { $1 }
        if next != activity { activity = next }
    }
}
