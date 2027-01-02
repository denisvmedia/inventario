import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

extension ListedItem {
    static func sample(
        _ id: String, area: Area.ID? = nil, status: ItemStatus? = .inUse, warranty: String = "", value: Decimal? = nil,
        type: String = "", isDraft: Bool = false, cover: String? = nil
    ) -> ListedItem {
        ListedItem(
            id: id, name: "Item \(id)", assetID: "A-\(id)", status: status, type: type, area: area, isDraft: isDraft,
            warrantyExpiry: Day(warranty), prices: .sample(value),
            cover: cover.map { ItemCover(fileID: $0, thumbnails: nil) }
        )
    }

    /// The items `0`, `1` and so on, with `prefix` before the number. Each has a cover of its own when `hasCovers`
    /// says so.
    static func samples(_ count: Int, prefix: String = "", hasCovers: Bool = false) -> [ListedItem] {
        (0..<count).map { .sample("\(prefix)\($0)", cover: hasCovers ? "photo-\($0)" : nil) }
    }
}

extension ItemPrices {
    /// `value` in euros.
    static func sample(_ value: Decimal?) -> ItemPrices {
        ItemPrices(purchase: nil, currency: "", converted: nil, current: value)
    }
}

/// A server that finds the same items for each query, unless a test tells it something else.
nonisolated final class StubItems: ItemService {
    struct Request: Equatable {
        let query: CatalogQuery
        let page: Int
        let size: Int
    }

    struct Answers {
        var items: [ListedItem] = []
        /// How many items the archive has.
        var archived: Result<Int, Failure> = .success(0)
        var failure: Failure?
        var activity: Result<[ListedItem.ID: ItemActivity], Failure> = .success([:])
        /// The requests for items without those for the archive.
        var requests: [Request] = []
        /// The items of each request for loans and services.
        var activityRequests: [[ListedItem.ID]] = []
        /// Runs before the next answer with items.
        var before: (@Sendable () async throws -> Void)?
        /// Runs before the next answer with loans and services.
        var beforeActivity: (@Sendable () async -> Void)?
    }

    private let answers: Mutex<Answers>

    init(_ items: [ListedItem] = []) {
        answers = Mutex(Answers(items: items))
    }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    func items(
        of inventory: Inventory, _ query: CatalogQuery, page: Int, size: Int
    ) async throws -> Page<ListedItem> {
        if query.isArchive, size == 1 {
            return Page(entries: [], hasMore: false, total: try now.archived.get())
        }
        let before = answers.withLock { answers in
            answers.requests.append(Request(query: query, page: page, size: size))
            defer { answers.before = nil }
            return answers.before
        }
        try await before?()
        let now = now
        if let failure = now.failure { throw failure }
        let entries = now.items.dropFirst((page - 1) * size).prefix(size)
        return Page(entries: Array(entries), hasMore: page * size < now.items.count, total: now.items.count)
    }

    func activity(of items: [ListedItem.ID], in inventory: Inventory) async throws -> [ListedItem.ID: ItemActivity] {
        let before = answers.withLock { answers in
            answers.activityRequests.append(items)
            defer { answers.beforeActivity = nil }
            return answers.beforeActivity
        }
        await before?()
        return try now.activity.get().filter { items.contains($0.key) }
    }
}

/// Holds back an answer until it opens, also in a task that is canceled.
nonisolated final class Gate: Sendable {
    private let (stream, continuation) = AsyncStream.makeStream(of: Void.self)

    func open() { continuation.finish() }
    func wait() async { await Task { for await _ in stream {} }.value }
}

extension Catalog {
    /// The rows and all that the list says about them.
    func load(_ query: CatalogQuery) async {
        await loadRows(query)
        await loadDetails()
    }
}
