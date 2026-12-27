import Foundation

extension Connection {
    /// One page of the files on the server that can be attached to something. Those that belong to nothing yet come
    /// first, and the newest before the older ones. The first page has the number 1.
    public func attachableFiles(
        in inventory: Inventory, search: String, page: Int
    ) async throws -> Page<Attachment> {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var query = [
            URLQueryItem(name: "picker", value: "true"), URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "limit", value: String(PageSize.scrolled))
        ]
        if !search.isEmpty { query.append(URLQueryItem(name: "search", value: search)) }
        let answer = try await api(OneItem.files, inventory.slug, query: query)
        let total = answer["meta"]["total"].int ?? 0
        return Page(
            entries: try Attachment.list(in: answer), hasMore: page * PageSize.scrolled < total, total: total
        )
    }

    /// Attaches a file that the server has already.
    public func attach(_ file: Attachment, to target: UploadTarget) async throws {
        guard let link = target.link(isPicture: file.isPicture) else { return }
        _ = try await api(UploadCalls.attach, target.inventory, file.id, body: link)
    }
}

extension UploadTarget {
    /// What the server needs to attach a file here. Nil when it is attached to nothing.
    ///
    /// The page shows the file in the group `meta`. An item and a draft keep their documents apart, so the server files
    /// a photo of one there by itself. A place has one set of files next to its pictures.
    func link(isPicture: Bool) -> JSONValue? {
        guard let entity else { return nil }
        let group = isPicture ? "images" : kind.hasDocuments ? "documents" : "files"
        return [
            "data": [
                "type": "file-links",
                "attributes": [
                    "entity_type": .text(kind.rawValue), "entity_id": .text(entity), "meta": .text(group)
                ]
            ]
        ]
    }
}
