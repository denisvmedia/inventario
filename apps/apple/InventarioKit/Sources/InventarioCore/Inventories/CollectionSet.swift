/// The ready-made item types and custom fields for collections, as an inventory has them.
public struct CollectionSet: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        /// The name of the entry in the set, which no person changes.
        public let id: String
        public let name: String
        public let isPresent: Bool
        /// Another member of this set has been renamed to this name.
        public let isTaken: Bool
        /// The id of the type or the field that goes when the set is removed. Nil when it stays, or is not there.
        let removable: String?

        public init(id: String, name: String, isPresent: Bool, isTaken: Bool = false, removable: String? = nil) {
            self.id = id
            self.name = name
            self.isPresent = isPresent
            self.isTaken = isTaken
            self.removable = removable
        }

        /// Whether nothing uses it, so that it can go.
        public var isUnused: Bool { removable != nil }
    }

    /// Whether adding the set would change nothing.
    public let isComplete: Bool
    public let types: [Entry]
    public let fields: [Entry]
    /// Names that the server kept because they stopped being removable after confirmation.
    public let kept: [String]

    public init(isComplete: Bool, types: [Entry], fields: [Entry], kept: [String] = []) {
        self.isComplete = isComplete
        self.types = types
        self.fields = fields
        self.kept = kept
    }

    /// The server deletes only what the person has read in the question, so it wants the ids.
    fileprivate var removal: JSONValue {
        let attributes: JSONObject = [
            "item_type_ids": JSONValue(types.compactMap(\.removable)),
            "custom_field_ids": JSONValue(fields.compactMap(\.removable))
        ]
        return ["data": ["type": "item_sets", "attributes": .object(attributes)]]
    }
}

extension CollectionSet: WireModel {
    enum Field: String, CaseIterable {
        case complete
        case types = "item_types"
        case fields = "custom_fields"
    }

    enum EntryField: String {
        case key, name, state, removable
        case type = "item_type_id"
        case field = "custom_field_id"
    }

    enum MetaField: String, CaseIterable {
        case types = "kept_item_types"
        case fields = "kept_custom_fields"
    }

    static let schemas = [
        WireSchema("jsonapi.ItemSetMeta", MetaField.allCases),
        WireSchema("jsonapi.ItemSetView", Field.allCases),
        WireSchema("jsonapi.ItemSetItemTypeView", [EntryField.key, .name, .state, .removable, .type]),
        WireSchema("jsonapi.ItemSetFieldView", [EntryField.key, .name, .state, .removable, .field])
    ]

    init(_ answer: JSONValue) throws(Failure) {
        let data = answer["data"]["attributes"]
        let meta = answer["meta"]
        let kept = meta[MetaField.types].list + meta[MetaField.fields].list
        guard let isComplete = data[Field.complete].flag else { throw .unexpected }
        self.init(
            isComplete: isComplete, types: data[Field.types].list.map { Self.entry($0, id: .type) },
            fields: data[Field.fields].list.map { Self.entry($0, id: .field) },
            kept: kept.map { $0.text }.filter { !$0.isEmpty }
        )
    }

    private static func entry(_ row: JSONValue, id: EntryField) -> Entry {
        let state = row[EntryField.state].text
        let isUnused = row[EntryField.removable].flag ?? false
        return Entry(
            id: row[EntryField.key].text, name: row[EntryField.name].text,
            isPresent: ["added", "own"].contains(state), isTaken: state == "taken",
            removable: isUnused ? row[id].text : nil
        )
    }
}

extension Connection {
    public func collectionSet(of inventory: Inventory) async throws -> CollectionSet {
        try CollectionSet(try await api(CollectionTypes.read, inventory.id))
    }

    /// Adds what is missing.
    public func addCollectionSet(to inventory: Inventory) async throws -> CollectionSet {
        try CollectionSet(try await api(CollectionTypes.add, inventory.id))
    }

    /// Deletes what `set` shows as unused, except for what somebody has begun to use in the meantime.
    public func removeUnused(of set: CollectionSet, from inventory: Inventory) async throws -> CollectionSet {
        try CollectionSet(try await api(CollectionTypes.remove, inventory.id, body: set.removal))
    }
}
