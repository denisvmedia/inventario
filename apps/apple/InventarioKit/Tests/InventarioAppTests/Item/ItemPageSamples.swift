import Foundation
import Synchronization

@testable import InventarioApp
@testable import InventarioCore

extension Item {
    /// An item with these fields, as the server sends them.
    static func sample(
        _ id: String = "1", _ fields: JSONObject = [:], meta: JSONValue = [:]
    ) throws -> Item {
        var attributes: JSONObject = ["name": "Bicycle", "status": "in_use", "count": 1, "revision": 3]
        fields.forEach { attributes[$0] = $1 }
        return try Item(["data": ["id": .text(id), "attributes": .object(attributes)], "meta": meta])
    }
}

extension Attachment {
    static func sample(
        _ id: String, type: String = "image/jpeg", kind: String = "", title: String = "",
        links: [(type: String, id: String)] = []
    ) throws -> Attachment {
        let links = links.map { link -> JSONValue in
            [
                "id": .text("\(link.type)-\(link.id)"), "entity_type": .text(link.type), "entity_id": .text(link.id),
                "entity_name": .text("Name of \(link.id)"), "meta": .text(kind)
            ]
        }
        return try Attachment([
            "id": .text(id),
            "attributes": [
                "title": .text(title), "mime_type": .text(type), "category": .text(kind), "links": .list(links)
            ]
        ])
    }
}

extension Workspace {
    static func sample(_ service: StubInventories = StubInventories(), role: Role = .owner) async throws -> Workspace {
        let active = try await Connections.Active.sample()
        guard let owner = active.owner else { throw Failure.unexpected }
        return Workspace(
            .sample("home", role: role), among: [], active: active, owner: owner, service: service
        )
    }
}

/// A server with one item, without a network.
nonisolated final class StubItemService: ItemPageService {
    struct Answers {
        var item: Result<Item, Failure>
        var files: [Result<Page<Attachment>, Failure>] = [.success(Page(entries: [], hasMore: false))]
        var documents: Result<[LinkedDocument], Failure> = .success([])
        var care: Result<[CareRecord], Failure> = .success([])
        /// The numbers of the pages of files that somebody has asked for.
        var filePages: [Int] = []
        var itemRequests = 0
    }

    private let answers: Mutex<Answers>

    init(_ item: Result<Item, Failure>) {
        answers = Mutex(Answers(item: item))
    }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    func item(_ id: Item.ID, in inventory: Inventory) async throws -> Item {
        try answers.withLock {
            $0.itemRequests += 1
            return try $0.item.get()
        }
    }

    func files(ofItem id: Item.ID, in inventory: Inventory, page: Int) async throws -> Page<Attachment> {
        try answers.withLock {
            $0.filePages.append(page)
            return try $0.files[min(page, $0.files.count) - 1].get()
        }
    }

    func documents(ofItem id: Item.ID, in inventory: Inventory) async throws -> [LinkedDocument] {
        try now.documents.get()
    }

    func care(ofItem id: Item.ID, in inventory: Inventory) async throws -> [CareRecord] {
        try now.care.get()
    }
}
