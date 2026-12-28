import Foundation
import InventarioCore
import Observation

/// One list of items: what it looks for, and what came back.
@Observable
final class ItemList {
    /// What the list shows again after the app has left the memory.
    nonisolated struct Kept: Codable {
        /// The text of the query.
        var query: String
        var pages = 1
        /// The first item in sight.
        var item: ListedItem.ID?
        var selected: Set<ListedItem.ID>?
    }

    /// A list that was longer than this starts at its top after the app has left the memory.
    static let longest = 7 * Catalog.bundle

    let selection: Selection
    let catalog: Catalog
    /// What the list was opened for. It is the subject of the page, so it is no filter that the person can take away.
    let start: CatalogQuery
    private(set) var query: CatalogQuery
    private(set) var beginnings = 0
    private(set) var returns = 0
    @ObservationIgnored let place = ListPlace()
    @ObservationIgnored private let course: ListCourse<CatalogQuery>

    typealias Request = ListCourse<CatalogQuery>.Request

    /// `wanted` is the query that the list was opened with.
    init(
        _ wanted: CatalogQuery = CatalogQuery(), kept: Kept? = nil, in inventory: Inventory, service: any ItemService,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        // Several conditions at once, as in a saved view, stay filters.
        start = wanted.isSubject ? wanted.subject : CatalogQuery()
        query = (kept.map { CatalogQuery(text: $0.query) } ?? wanted).within(start)
        let pages = kept?.pages ?? 1
        selection = Selection(inventory.canWrite ? kept?.selected ?? [] : [])
        // Even a long selection must come back with its rows.
        let reset = pages > Self.longest && !selection.isActive
        catalog = Catalog(inventory, service: service, pages: reset ? 1 : pages)
        if pages <= Self.longest { place.awaited = kept?.item }
        course = ListCourse(clock: clock)
    }

    /// Whether the person has chosen something that narrows the list.
    var isFiltered: Bool { query.narrows(start) }
    var isNarrowed: Bool { isFiltered || !query.search.isEmpty }
    /// How many conditions the person has set, and whether there is an order.
    var filterCount: Int { query.filterCount(beyond: start) + (query.sort.isEmpty ? 0 : 1) }
    /// How many items the query finds. Until the next answer it is the number of the last one, and after a failure
    /// nobody knows it.
    var total: Int? { catalog.failure == nil ? catalog.total : nil }

    func search(_ next: CatalogQuery) {
        let limited = next.within(start)
        guard limited != query else { return }
        selection.end()
        query = limited
        place.awaited = nil
        place.hold(nil)
        beginnings += 1
    }

    func change(_ change: (inout CatalogQuery) -> Void) {
        var next = query
        change(&next)
        search(next)
    }

    /// Loads the list, unless it is here already: a page that another one has covered comes back as it was.
    func load(_ request: Request) async {
        let isTyped = catalog.asked.map { $0.query.search != request.query.search } ?? false
        await course.load(request, again: catalog.failure != nil, isTyped: isTyped) { [catalog, selection] query in
            await catalog.load(query)
            if selection.isActive, catalog.query == query, let rows = catalog.rows {
                selection.keep(only: Set(rows.map(\.id)))
            }
        }
    }

    /// Waits until the rows are those of this version or of a later one, so that the sign of a pull goes away with the
    /// old rows.
    func finish(_ version: Int) async {
        await course.finish(version) { catalog.isLoading }
    }

    /// Loads more pages until none of the rows in sight is near the end.
    func loadMore() async {
        while !place.sight.shown.isDisjoint(with: catalog.tail) {
            guard await catalog.loadMore() else { return }
        }
    }

    /// A tap on the open tab clears the list, and the next one leads to its top.
    func returnToStart() {
        if selection.isActive {
            selection.end()
        } else if isNarrowed {
            search(CatalogQuery { $0.sort = query.sort }.within(start))
        } else {
            returns += 1
        }
    }
}

extension ItemList: PlacedList {
    var rows: [ListedItem]? { catalog.rows }
    /// Never act on the old rows left in sight until the next answer.
    var selectable: [ListedItem] { answered == query ? rows ?? [] : [] }
    var selected: [ListedItem] { selectable.filter { selection.ids.contains($0.id) } }
    var answered: CatalogQuery? { catalog.query }
}

extension ItemList: KeptPage {
    var kept: String? {
        let kept = Kept(
            query: query.text, pages: catalog.pages(of: query), item: place.first(of: catalog.rows ?? []),
            selected: selection.ids
        )
        return (try? JSONEncoder().encode(kept)).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    static func kept(_ text: String?) -> Kept? {
        text.flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }
    }
}
