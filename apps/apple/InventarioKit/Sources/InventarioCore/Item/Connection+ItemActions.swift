import Foundation

extension Connection {
    /// Gives an item another status. `Failure.conflict` when the item is no longer the one that the person has seen;
    /// nothing is written then.
    public func change(_ change: StatusChange, of item: Item, in inventory: Inventory) async throws {
        try await rewrite(item.id, from: item.revision, in: inventory, as: try current()) { change.applied(to: $0) }
    }

    /// Changes the record of an item. The server keeps only what is in the request, so this reads the whole record and
    /// sends all of it back. `Failure.conflict` when its revision is another one; nothing is written then. The result
    /// is the new record.
    @discardableResult
    func rewrite(
        _ item: Item.ID, from revision: Int?, in inventory: Inventory, as start: SignedIn,
        _ change: (JSONObject) async throws -> JSONObject
    ) async throws -> JSONObject {
        let current = try await record(of: item, in: inventory, as: start)
        guard current["revision"]?.int == revision else { throw Failure.conflict }
        return try await write(try await change(current), to: item, in: inventory, as: start)
    }

    func record(of item: Item.ID, in inventory: Inventory, as start: SignedIn) async throws -> JSONObject {
        let row = try await call(OneItem.read, [inventory.slug, item], as: start)["data"]
        // An answer without a record would clear the whole item.
        guard case .object(let record) = row["attributes"], try row.needed("id") == item else {
            throw Failure.unexpected
        }
        return record
    }

    func write(
        _ record: JSONObject, to item: Item.ID, in inventory: Inventory, as start: SignedIn
    ) async throws -> JSONObject {
        try await call(
            OneItem.change, [inventory.slug, item], as: start,
            body: ["data": ["type": "commodities", "id": .text(item), "attributes": .object(record)]]
        )["data"]["attributes"].object
    }

    /// Says that somebody has looked at an item that was marked for a review.
    public func markReviewed(_ item: Item.ID, in inventory: Inventory) async throws {
        _ = try await api(
            OneItem.review, inventory.slug, item,
            body: ["data": ["type": "commodity_draft_mark", "attributes": ["draft": false]]]
        )
    }

    public func moveToTrash(_ item: Item.ID, in inventory: Inventory) async throws {
        _ = try await api(OneItem.trash, inventory.slug, item)
    }

    /// Makes a photo of an item its cover. The server takes only a file that is filed under the photos of the item.
    public func setCover(_ photo: Attachment.ID, of item: Item.ID, in inventory: Inventory) async throws {
        _ = try await api(
            OneItem.cover, inventory.slug, item,
            body: ["data": ["type": "commodity_cover", "attributes": ["file_id": .text(photo)]]]
        )
    }

    /// Takes a file away from an item. The file itself stays. It can be attached more than once, and somebody else can
    /// be faster.
    public func unlink(_ file: Attachment, from item: Item.ID, in inventory: Inventory) async throws {
        try await remove(file.links(to: item), of: file, in: inventory)
    }

    func remove(_ links: [Attachment.Link], of file: Attachment, in inventory: Inventory) async throws {
        for link in links {
            do {
                _ = try await api(Files.removeLink, inventory.slug, file.id, link.id)
            } catch Failure.missing {}
        }
    }

    /// Links a document in another system. The server makes a title from the address when `title` is blank.
    public func linkDocument(
        _ address: String, title: String, to item: Item.ID, in inventory: Inventory
    ) async throws {
        _ = try await api(
            OneItem.linkDocument, inventory.slug, item,
            body: ["data": [
                "type": "document_references",
                "attributes": ["url": .text(address.trimmed), "title": .text(title.trimmed)]
            ]]
        )
    }

    /// The document itself stays where it is.
    public func removeDocument(
        _ document: LinkedDocument.ID, from item: Item.ID, in inventory: Inventory
    ) async throws {
        _ = try await api(OneItem.removeDocument, inventory.slug, item, document)
    }

    /// Calls an operation as the sign-in that a longer piece of work has begun with. When that one is over, it ends
    /// with `Failure.expired`, also when somebody else is signed in on this connection by then.
    func call(
        _ operation: APIOperation, _ parameters: [String], as start: SignedIn, query: [URLQueryItem] = [],
        body: JSONValue? = nil
    ) async throws -> JSONValue {
        let url = try endpoint.api(operation, parameters, query: query)
        let call = Call(method: operation.method, url: url, body: body.map(Call.Body.json) ?? .empty)
        return try await authorized(as: start) { try await self.json(call, as: $0).value }
    }
}
