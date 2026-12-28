import Foundation

extension Connection {
    /// One page of the files that `query` finds, the newest first. The first page has the number 1.
    public func files(
        in inventory: Inventory, _ query: FileQuery, page: Int = 1, size: Int = PageSize.scrolled
    ) async throws -> Page<Attachment> {
        let parameters = query.parameters + [
            URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "limit", value: String(size))
        ]
        let answer = try await api(OneItem.files, inventory.slug, query: parameters)
        let total = answer["meta"]["total"].int ?? 0
        return Page(entries: try Attachment.list(in: answer), hasMore: page * size < total, total: total)
    }

    /// The tags of files. Items have others.
    public func fileTags(of inventory: Inventory) async throws -> [ItemTag] {
        try await whole(
            SharedLists.tags, in: inventory, query: ["kind": "file"], count: "total", read: ItemTag.init
        )
    }

    public func details(of file: Attachment.ID, in inventory: Inventory) async throws -> FileDetails {
        FileDetails(Self.fields(of: try await api(Files.one, inventory.slug, file)))
    }

    /// Changes a file. False when the server has kept its kind: up to version 0.10.0 it takes everything else.
    public func save(_ details: FileDetails, of file: Attachment.ID, in inventory: Inventory) async throws -> Bool {
        let answer = try await api(
            UploadCalls.change, inventory.slug, file,
            body: ["data": ["type": "files", "id": .text(file), "attributes": details.fields]]
        )
        let kind = FileDetails(Self.fields(of: answer)).kind
        return kind == nil || details.kind == nil || kind == details.kind
    }

    /// Some answers have the fields of a file in the row itself, and some have no "data" around it.
    private static func fields(of answer: JSONValue) -> JSONValue {
        let row = answer["data"].isNull ? answer : answer["data"]
        return row["attributes"].isNull ? row : row["attributes"]
    }

    /// Moves a file to Trash. The server deletes a backup for good.
    public func moveToTrash(file: Attachment.ID, in inventory: Inventory) async throws {
        do {
            _ = try await api(Files.trash, inventory.slug, file)
        } catch Failure.missing {
            // Somebody was faster, or the answer to an earlier try got lost.
        }
    }

    public func moveToTrash(files: [Attachment.ID], in inventory: Inventory) async -> ChangeResult {
        await change(files, "files", with: Files.trashSeveral, in: inventory)
    }

    /// `added` has the slugs of tags and the texts of new ones, and `removed` has slugs. No tag is in both.
    public func changeTags(
        ofFiles files: [Attachment.ID], added: [String], removed: [String], in inventory: Inventory
    ) async -> ChangeResult {
        await change(
            files, "files", with: Files.changeSeveral, in: inventory,
            ["patch": ["tags": ["add": JSONValue(added), "remove": JSONValue(removed)]]]
        )
    }

    /// Lets the server look for items on a photo or a document. Returns the id of the review of what it finds. With the
    /// same `key` it starts one review, however often it is asked.
    public func startReview(of file: Attachment.ID, key: String, in inventory: Inventory) async throws -> String {
        try await api(
            Scans.startReview, inventory.slug,
            body: [
                "data": [
                    "type": "intake_sessions",
                    "attributes": ["client_key": .text(key), "sources": [["file_ids": [.text(file)]]]]
                ]
            ]
        )["data"].needed("id")
    }
}

extension Attachment {
    /// Whether the server can look for items on it.
    public var canBeScanned: Bool { ["image/jpeg", "image/png", "application/pdf"].contains(mimeType) }
}
