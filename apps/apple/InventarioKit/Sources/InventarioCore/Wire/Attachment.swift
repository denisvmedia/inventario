/// A file that the server keeps.
public struct Attachment: Sendable, Hashable, Codable, Identifiable {
    /// What a file is attached to.
    public struct Link: Sendable, Hashable, Codable, Identifiable {
        public let id: String
        /// "commodity", "area", "location" or "export".
        public let entityType: String
        public let entityId: String
        public let entityName: String
    }

    public let id: String
    public let title: String
    public let mimeType: String
    /// Nil for a kind that this version does not know.
    public let kind: FileKind?
    public let links: [Link]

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
    }

    static let schemas = [WireSchema("models.FileEntity", Field.allCases)] + Link.schemas

    /// Some answers have the fields of a file in the row itself.
    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"].isNull ? row : row["attributes"]
        id = try row.needed("id")
        title = data[Field.title].text.isBlank ? data[Field.path].text : data[Field.title].text
        mimeType = data[Field.mimeType].text
        kind = FileKind(rawValue: data[Field.kind].text)
        links = data[Field.links].list.map(Link.init)
    }
}

extension Attachment.Link: WireModel {
    enum Field: String, CaseIterable {
        case id
        case entityType = "entity_type"
        case entityId = "entity_id"
        case entityName = "entity_name"
    }

    static let schemas = [WireSchema("models.FileLink", Field.allCases)]

    init(_ data: JSONValue) {
        id = data[Field.id].text
        entityType = data[Field.entityType].text
        entityId = data[Field.entityId].text
        entityName = data[Field.entityName].text
    }
}
