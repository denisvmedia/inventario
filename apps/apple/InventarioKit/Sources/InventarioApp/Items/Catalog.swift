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
    /// The load whose details are complete.
    @ObservationIgnored private var detailed: Int?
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
    /// Whether all rows come at once, and whether some are still missing for that.
    var isWhole: Bool {
        get { found.isWhole }
        set { found.isWhole = newValue }
    }
    var isPartly: Bool { found.isPartly }
    var isComplete: Bool { found.isComplete }

    func pages(of query: CatalogQuery) -> Int { found.pages(of: query) }

    /// Loads a query from its start, and the same query as far as it was. The rows stay until the new ones are there.
    func loadRows(_ next: CatalogQuery) async { _ = await found.load(next) }

    /// Loads what the list says about the rows, unless it is here already. The list can be used without it.
    func loadDetails() async {
        let own = found.turn
        guard detailed != own, let query, let rows, !isLoading, failure == nil, !Task.isCancelled else { return }
        async let archive: Void = countArchive(of: query, turn: own)
        async let activity: Void = loadActivity(of: rows, turn: own)
        _ = await (archive, activity)
        if !Task.isCancelled, own == found.turn { detailed = own }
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
        // A canceled request says nothing, and the one that came after it may have an answer already.
        if !Task.isCancelled, own == self.found.turn { archived = found }
    }

    /// The answer names each of the `rows`. What another page has got in the meantime stays. Where a part fails, nobody
    /// knows what is lent out, and the old answer could be wrong by now.
    private func loadActivity(of rows: [ListedItem], turn own: Int) async {
        let parts = stride(from: 0, to: rows.count, by: PageSize.scrolled).map { start in
            rows[start..<min(start + PageSize.scrolled, rows.count)].map(\.id)
        }
        await withTaskGroup(of: (ids: [ListedItem.ID], found: [ListedItem.ID: ItemActivity]?).self) { group in
            var rest = parts.makeIterator()
            func begin() {
                guard let ids = rest.next() else { return }
                group.addTask { [service, inventory] in
                    (ids, try? await service.activity(of: ids, in: inventory))
                }
            }
            for _ in 0..<Self.bundle { begin() }
            for await part in group {
                // A canceled load fails, too, and says nothing about the items.
                guard own == self.found.turn, !Task.isCancelled else { return group.cancelAll() }
                begin()
                var next = activity
                for id in part.ids { next[id] = part.found?[id] }
                if next != activity { activity = next }
            }
        }
    }
}
