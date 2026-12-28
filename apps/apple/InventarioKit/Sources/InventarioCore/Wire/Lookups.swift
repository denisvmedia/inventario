/// A tag of items or of files. Items name it by its slug.
public struct ItemTag: Sendable, Hashable, Identifiable {
    /// The most code points that the server takes for a new one.
    public static let longestLabel = 64

    public let id: String
    public let slug: String
    public let label: String
    /// Nil for a color that this version does not know.
    public let color: TagColor?
    /// How many items have it.
    public let itemCount: Int
    public private(set) var fileCount = 0
}

/// Where items were bought.
public struct Seller: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let website: String
    public let contact: String
    public let note: String
    public let itemCount: Int
}

/// A field that the inventory adds to its items.
public struct CustomField: Sendable, Equatable, Identifiable {
    /// One of the values of a list of choices.
    public struct Option: Sendable, Hashable, Identifiable {
        public let id: String
        public let label: String
        public internal(set) var itemCount = 0
    }

    /// An item type that has the field.
    public struct Template: Sendable, Equatable {
        /// The id of the item type.
        public let itemType: String
        /// What a new item of the type starts with.
        public let defaultValue: JSONValue
    }

    public let id: String
    public let name: String
    /// Nil for a kind that this version does not know.
    public let kind: CustomFieldKind?
    public let options: [Option]
    /// Items of every type have a field without templates.
    public let templates: [Template]
    /// How many items, items in Trash and drafts have a value.
    public let itemCount: Int
    public let trashedItemCount: Int
    public let draftCount: Int
}

/// The conditions of an item list, kept under a name.
public struct SavedView: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let icon: String
    /// The parameters of the item list.
    public let query: String
    /// Whether the server cannot run the query, for example because it names something that is gone.
    public let isBroken: Bool
    public let isShared: Bool
    public let canEdit: Bool
    public let canDelete: Bool
}

extension ItemTag: WireModel {
    enum Field: String, CaseIterable {
        case id, slug, label, color, meta
    }

    enum MetaField: String {
        case usage
        case items = "commodities"
        case files
    }

    static let schemas = [
        WireSchema("jsonapi.TagListItem", Field.allCases), WireSchema("jsonapi.TagMeta", [MetaField.usage]),
        WireSchema("registry.TagUsage", [MetaField.items, .files])
    ]

    /// A tag has its fields in the row itself.
    init(_ row: JSONValue) throws(Failure) {
        id = try row.needed(Field.id)
        slug = try row.needed(Field.slug)
        label = row[Field.label].text
        color = TagColor(rawValue: row[Field.color].text)
        fileCount = row[Field.meta][MetaField.usage][MetaField.files].int ?? 0
        itemCount = row[Field.meta][MetaField.usage][MetaField.items].int ?? 0
    }
}

extension Seller: WireModel {
    enum Field: String, CaseIterable {
        case name, website, contact, note
        case itemCount = "item_count"
    }

    static let schemas = [WireSchema("jsonapi.SellerView", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        name = data[Field.name].text
        website = data[Field.website].text
        contact = data[Field.contact].text
        note = data[Field.note].text
        itemCount = data[Field.itemCount].int ?? 0
    }
}

extension CustomField: WireModel {
    enum Field: String, CaseIterable {
        case name, options, templates
        case kind = "type"
        case itemCount = "item_count"
        case trashedItemCount = "trashed_item_count"
        case draftCount = "draft_count"
    }

    enum OptionField: String, CaseIterable {
        case id, label
        case itemCount = "item_count"
    }

    enum TemplateField: String, CaseIterable {
        case itemType = "item_type_id"
        case defaultValue = "default_value"
    }

    static let schemas = [
        WireSchema("jsonapi.CustomFieldView", Field.allCases),
        WireSchema("jsonapi.CustomFieldOptionView", OptionField.allCases),
        WireSchema("models.CustomFieldTemplate", TemplateField.allCases)
    ]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        name = data[Field.name].text
        kind = CustomFieldKind(rawValue: data[Field.kind].text)
        options = data[Field.options].list.map {
            Option(
                id: $0[OptionField.id].text, label: $0[OptionField.label].text,
                itemCount: $0[OptionField.itemCount].int ?? 0
            )
        }
        templates = data[Field.templates].list.map {
            Template(itemType: $0[TemplateField.itemType].text, defaultValue: $0[TemplateField.defaultValue])
        }
        itemCount = data[Field.itemCount].int ?? 0
        trashedItemCount = data[Field.trashedItemCount].int ?? 0
        draftCount = data[Field.draftCount].int ?? 0
    }
}

extension SavedView: WireModel {
    enum Field: String, CaseIterable {
        case name, icon, query
        case error = "query_error"
        case isShared = "shared"
        case canEdit = "can_edit"
        case canDelete = "can_delete"
    }

    static let schemas = [WireSchema("jsonapi.SavedViewAttributes", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        name = data[Field.name].text
        icon = data[Field.icon].text
        query = data[Field.query].text
        isBroken = !data[Field.error].isNull
        isShared = data[Field.isShared].flag ?? false
        canEdit = data[Field.canEdit].flag ?? false
        canDelete = data[Field.canDelete].flag ?? false
    }
}
