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
    }

    /// How long the person has to stop typing before the list looks for the text.
    static let pause = Duration.milliseconds(250)
    /// A list that was longer than this starts at its top after the app has left the memory.
    static let longest = 7 * Catalog.bundle

    let catalog: Catalog
    /// What the list was opened for. It is the subject of the page, so it is no filter that the person can take away.
    let start: CatalogQuery
    private(set) var query: CatalogQuery
    /// Goes up when the list has to begin at its top, because it looks for something else.
    private(set) var beginnings = 0
    /// Goes up when the person asks for the top.
    private(set) var returns = 0
    @ObservationIgnored let place = ListPlace()
    /// What the rows are the answer to.
    @ObservationIgnored private var read: Request?
    /// The version that the last load was for.
    @ObservationIgnored private var version: Int?
    @ObservationIgnored private let clock: any Clock<Duration>

    /// Two of them are the same when nothing has to be loaded.
    struct Request: Hashable {
        let query: CatalogQuery
        /// The version of the workspace.
        let version: Int
    }

    /// `wanted` is the query that the list was opened with.
    init(
        _ wanted: CatalogQuery = CatalogQuery(), kept: Kept? = nil, in inventory: Inventory, service: any ItemService,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        // Several conditions at once, as in a saved view, stay filters.
        start = wanted.isSubject ? wanted.subject : CatalogQuery()
        query = (kept.map { CatalogQuery(text: $0.query) } ?? wanted).within(start)
        let pages = kept?.pages ?? 1
        catalog = Catalog(inventory, service: service, pages: pages > Self.longest ? 1 : pages)
        if pages <= Self.longest { place.awaited = kept?.item }
        self.clock = clock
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
        guard request != read || catalog.failure != nil else { return }
        // Only typing waits. A chosen filter shows at once.
        if let asked = catalog.asked, asked.query.search != request.query.search {
            guard (try? await clock.sleep(for: Self.pause)) != nil else { return }
        }
        // A load that is canceled halfway can already have changed the rows.
        read = nil
        version = request.version
        await catalog.load(request.query)
        if !Task.isCancelled { read = request }
    }

    /// Waits until the rows are those of this version or of a later one, so that the sign of a pull goes away with the
    /// old rows.
    func finish(_ version: Int) async {
        while (self.version ?? -1) < version || catalog.isLoading {
            guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
        }
    }

    /// The item that has to come into sight now that the first rows are there.
    func takeAwaited() -> ListedItem.ID? {
        defer { place.awaited = nil }
        guard let item = place.awaited, catalog.rows?.contains(where: { $0.id == item }) == true else { return nil }
        place.hold(item)
        return item
    }

    /// Loads more pages until none of the rows in sight is near the end.
    func loadMore() async {
        while !place.sight.shown.isDisjoint(with: catalog.tail) {
            guard await catalog.loadMore() else { return }
        }
    }

    /// A tap on the open tab clears the list, and the next one leads to its top.
    func returnToStart() {
        if isNarrowed {
            search(CatalogQuery { $0.sort = query.sort }.within(start))
        } else {
            returns += 1
        }
    }
}

extension ItemList: KeptPage {
    var kept: String? {
        let kept = Kept(query: query.text, pages: catalog.pages(of: query), item: place.first(of: catalog.rows ?? []))
        return (try? JSONEncoder().encode(kept)).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    static func kept(_ text: String?) -> Kept? {
        text.flatMap { try? JSONDecoder().decode(Kept.self, from: Data($0.utf8)) }
    }
}
