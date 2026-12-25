import Foundation

/// What happens with an item right now.
public struct ItemActivity: Sendable, Hashable {
    public let isLent: Bool
    public let isInService: Bool

    public init(isLent: Bool = false, isInService: Bool = false) {
        self.isLent = isLent
        self.isInService = isInService
    }
}

extension Connection {
    /// One page of the items that `query` finds. The first page has the number 1.
    public func items(
        of inventory: Inventory, _ query: CatalogQuery, page: Int = 1, size: Int = PageSize.scrolled
    ) async throws -> Page<ListedItem> {
        let parameters = query.parameters.map { URLQueryItem(name: $0.name, value: $0.value) } + [
            URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "per_page", value: String(size))
        ]
        let answer = try await api(Items.list, inventory.slug, query: parameters)
        let meta = answer["meta"]
        let covers = meta[ListedItem.MetaField.covers]
        var items: [ListedItem] = []
        for row in try answer.rows() { items.append(try ListedItem(row, covers: covers)) }
        return Page(
            entries: items, hasMore: page < meta[ListedItem.MetaField.pages].int ?? 0,
            total: meta[ListedItem.MetaField.total].int
        )
    }

    /// Which of the items are lent out or in service.
    public func activity(
        of items: [ListedItem.ID], in inventory: Inventory
    ) async throws -> [ListedItem.ID: ItemActivity] {
        guard !items.isEmpty else { return [:] }
        let query = items.map { URLQueryItem(name: "commodity_id", value: $0) }
        async let loans = api(Items.loanCounts, inventory.slug, query: query)["data"]
        async let services = api(Items.serviceCounts, inventory.slug, query: query)["data"]
        let (lent, inService) = try await (loans, services)
        return Dictionary(uniqueKeysWithValues: Set(items).map { id in
            (id, ItemActivity(isLent: lent[id].int ?? 0 > 0, isInService: inService[id].int ?? 0 > 0))
        })
    }
}
