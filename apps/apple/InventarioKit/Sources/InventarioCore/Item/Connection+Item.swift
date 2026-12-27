import Foundation

extension Connection {
    /// Everything about one item, except its files. `Failure.missing` when it is in Trash or gone.
    public func item(_ id: Item.ID, in inventory: Inventory) async throws -> Item {
        try Item(try await api(OneItem.read, inventory.slug, id))
    }

    /// One page of the photos and documents of an item. The first page has the number 1.
    public func files(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<Attachment> {
        try await files(linkedTo: "commodity", id, in: inventory, page: page)
    }

    /// `type` is the word of the server for what has the files.
    func files(
        linkedTo type: String, _ id: String, in inventory: Inventory, page: Int
    ) async throws -> Page<Attachment> {
        let query = [
            URLQueryItem(name: "linked_entity_type", value: type), URLQueryItem(name: "linked_entity_id", value: id),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(PageSize.scrolled))
        ]
        let answer = try await api(OneItem.files, inventory.slug, query: query)
        let total = answer["meta"]["total"].int ?? 0
        return Page(
            entries: try Attachment.list(in: answer), hasMore: page * PageSize.scrolled < total, total: total
        )
    }

    /// The documents in other systems that an item points to. `Failure.missing` on a server that knows none.
    public func documents(ofItem id: Item.ID, in inventory: Inventory) async throws -> [LinkedDocument] {
        let query = [URLQueryItem(name: "commodity_id", value: id)]
        var documents: [LinkedDocument] = []
        for row in try await api(OneItem.documents, inventory.slug, query: query).rows() {
            documents.append(try LinkedDocument(row))
        }
        return documents
    }

    /// One page of the changes of an item, the newest first. The first page has the number 1.
    public func history(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<ItemEvent> {
        let query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(PageSize.records))
        ]
        let answer = try await api(OneItem.events, inventory.slug, id, query: query)
        let total = answer["meta"][ItemEvent.PageField.total].int ?? 0
        var events: [ItemEvent] = []
        for row in try answer.rows() { events.append(try ItemEvent(row)) }
        return Page(entries: events, hasMore: page * PageSize.records < total, total: total)
    }
}
