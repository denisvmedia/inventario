/// What a person can change about a file.
public struct FileDetails: Sendable, Equatable {
    /// The most code points that the server takes.
    private enum Limit {
        static let title = 255
        static let description = 1000
    }

    public var title: String { didSet { title = title.cut(to: Limit.title) } }
    public var description: String { didSet { description = description.cut(to: Limit.description) } }
    /// The slugs of the tags. A tag that is new has the text that was typed, and the server makes its slug.
    public var tags: [String]
    /// Nil for a kind that this version does not know. It stays as it is then.
    public var kind: FileKind?

    public init(title: String, description: String = "", tags: [String] = [], kind: FileKind? = nil) {
        self.title = title
        self.description = description
        self.tags = tags
        self.kind = kind
    }

    public var isComplete: Bool { !title.isBlank }

    /// All of it goes to the server. Up to version 0.10.0 it clears what is missing.
    var fields: JSONValue {
        var fields: JSONObject = [
            "title": .text(title.trimmed), "description": .text(description.trimmed), "tags": JSONValue(tags)
        ]
        if let kind { fields["category"] = .text(kind.rawValue) }
        return .object(fields)
    }
}

extension FileDetails: WireModel {
    enum Field: String, CaseIterable {
        case title, path, description, tags
        case kind = "category"
    }

    static let schemas = [WireSchema("models.FileEntity", Field.allCases)]

    init(_ data: JSONValue) {
        // A file without a title is known by its name.
        title = data[Field.title].text.isBlank ? data[Field.path].text : data[Field.title].text
        description = data[Field.description].text
        tags = data[Field.tags].texts
        kind = FileKind(rawValue: data[Field.kind].text)
    }
}
