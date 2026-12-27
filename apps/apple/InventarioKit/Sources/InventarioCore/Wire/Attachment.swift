/// A file that the server keeps.
public struct Attachment: Sendable, Hashable, Codable, Identifiable {
    /// What a file is attached to.
    public struct Link: Sendable, Hashable, Codable, Identifiable {
        public let id: String
        /// "commodity", "area", "location" or "export".
        public let entityType: String
        public let entityId: String
        public let entityName: String
        /// The part of the thing that has the file, such as "images" or "documents".
        public let bucket: String
    }

    public let id: String
    public let title: String
    public let mimeType: String
    /// Nil for a kind that this version does not know.
    public let kind: FileKind?
    /// How many bytes it has. Nil when the server does not know it.
    public let size: Int?
    public let links: [Link]
    /// Where to read it. Nil when the answer did not say it, and then the server is asked before a download.
    private(set) var addresses: FileLinks?

    /// The addresses are not stored. Whoever has one may read the file, and it is good for some minutes only.
    private enum CodingKeys: CodingKey {
        case id, title, mimeType, kind, size, links
    }

    /// Whether it is an image. That can also be the scan of a receipt.
    public var isPhoto: Bool { mimeType.hasPrefix("image/") }
    /// Whether it is a photo of the thing itself. An image that is filed under documents is one of the documents.
    public var isPicture: Bool { isPhoto && kind != .documents }

    /// Its picture for a list. Nil for a file that the server makes no pictures of.
    public var preview: ItemCover? {
        guard isPhoto, addresses?.thumbnails.isEmpty != true else { return nil }
        return ItemCover(fileID: id, thumbnails: addresses?.thumbnails)
    }

    /// The attachments to an item.
    public func links(to item: Item.ID) -> [Link] {
        links.filter { $0.entityType == "commodity" && $0.entityId == item }
    }

    /// Whether the server takes it as the cover of an item: an image that is a photo by itself and also among the
    /// photos of the item.
    public func canBeCover(of item: Item.ID) -> Bool {
        isPhoto && kind == .images && links(to: item).contains { $0.bucket == "images" }
    }

    /// The server attaches no backup to an item and keeps none in Trash.
    public var isBackup: Bool { links.contains { $0.entityType == "export" } }
}

public enum FileKind: String, CaseIterable, Codable, Sendable {
    case images, documents, other
}

extension Attachment: WireModel {
    enum Field: String, CaseIterable {
        case title, path, links
        case mimeType = "mime_type"
        case kind = "category"
        case size = "size_bytes"
    }

    static let schemas = [WireSchema("models.FileEntity", Field.allCases)] + Link.schemas

    /// The files of a list, each with the links to it.
    static func list(in answer: JSONValue) throws(Failure) -> [Attachment] {
        var files: [Attachment] = []
        for row in try answer.rows() { files.append(try Attachment(row, in: answer)) }
        return files
    }

    /// Some answers have the fields of a file in the row itself. The links are in `answer`, next to the rows.
    init(_ row: JSONValue, in answer: JSONValue = .null) throws(Failure) {
        let data = row["attributes"].isNull ? row : row["attributes"]
        id = try row.needed("id")
        title = data[Field.title].text.isBlank ? data[Field.path].text : data[Field.title].text
        mimeType = data[Field.mimeType].text
        kind = FileKind(rawValue: data[Field.kind].text)
        size = data[Field.size].int.flatMap { $0 > 0 ? $0 : nil }
        links = data[Field.links].list.map(Link.init)
        addresses = FileLinks.of(id, in: answer)
    }
}

extension Attachment.Link: WireModel {
    enum Field: String, CaseIterable {
        case id
        case entityType = "entity_type"
        case entityId = "entity_id"
        case entityName = "entity_name"
        case bucket = "meta"
    }

    static let schemas = [WireSchema("models.FileLink", Field.allCases)]

    init(_ data: JSONValue) {
        id = data[Field.id].text
        entityType = data[Field.entityType].text
        entityId = data[Field.entityId].text
        entityName = data[Field.entityName].text
        bucket = data[Field.bucket].text
    }
}
