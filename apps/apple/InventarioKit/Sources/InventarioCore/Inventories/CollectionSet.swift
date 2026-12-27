/// The ready-made item types and custom fields for collections, as an inventory has them.
public struct CollectionSet: Sendable, Equatable {
    public struct Entry: Sendable, Equatable, Identifiable {
        /// The name of the entry in the set, which no person changes.
        public let id: String
        public let name: String
        public let isPresent: Bool
        /// The id of the type or the field that goes when the set is removed. Nil when it stays, or is not there.
        let removable: String?

        public init(id: String, name: String, isPresent: Bool, removable: String? = nil) {
            self.id = id
            self.name = name
            self.isPresent = isPresent
            self.removable = removable
        }

        /// Whether nothing uses it, so that it can go.
        public var isUnused: Bool { removable != nil }
    }

    /// Whether adding the set would change nothing.
    public let isComplete: Bool
    public let types: [Entry]
    public let fields: [Entry]

    public init(isComplete: Bool, types: [Entry], fields: [Entry]) {
        self.isComplete = isComplete
        self.types = types
        self.fields = fields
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

    static let schemas = [
        WireSchema("jsonapi.ItemSetView", Field.allCases),
        WireSchema("jsonapi.ItemSetItemTypeView", [EntryField.key, .name, .state, .removable, .type]),
        WireSchema("jsonapi.ItemSetFieldView", [EntryField.key, .name, .state, .removable, .field])
    ]

    init(_ answer: JSONValue) throws(Failure) {
        let data = answer["data"]["attributes"]
        guard let isComplete = data[Field.complete].flag else { throw .unexpected }
        self.init(
            isComplete: isComplete, types: data[Field.types].list.map { Self.entry($0, id: .type) },
            fields: data[Field.fields].list.map { Self.entry($0, id: .field) }
        )
    }

    private static func entry(_ row: JSONValue, id: EntryField) -> Entry {
        let isUnused = row[EntryField.removable].flag ?? false
        return Entry(
            id: row[EntryField.key].text, name: row[EntryField.name].text,
            // The others are "missing", and "taken" for one whose name another entry of the set has.
            isPresent: ["added", "own"].contains(row[EntryField.state].text), removable: isUnused ? row[id].text : nil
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
