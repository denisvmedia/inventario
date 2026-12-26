import Foundation

extension Connection {
    /// Gives an item another status. The server keeps only what is in the request, so this reads the whole record and
    /// sends all of it back. `Failure.conflict` when the item is no longer the one that the person has seen; nothing is
    /// written then.
    public func change(_ change: StatusChange, of item: Item, in inventory: Inventory) async throws {
        let row = try await api(OneItem.read, inventory.slug, item.id)["data"]
        // An answer without a record would clear the whole item.
        guard case .object(let current) = row["attributes"], try row.needed("id") == item.id else {
            throw Failure.unexpected
        }
        guard current["revision"]?.int == item.revision else { throw Failure.conflict }
        _ = try await api(
            OneItem.change, inventory.slug, item.id,
            body: ["data": [
                "type": "commodities", "id": .text(item.id), "attributes": .object(change.applied(to: current))
            ]]
        )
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
}
