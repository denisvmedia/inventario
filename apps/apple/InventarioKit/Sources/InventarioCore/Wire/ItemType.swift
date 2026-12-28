/// A type of items. It goes by its short name, the id is only for changing the type itself.
public struct ItemType: Sendable, Hashable, Identifiable {
    public let id: String
    public let slug: String
    public let name: String
    public let icon: String
    public private(set) var itemCount = 0
    public private(set) var trashedItemCount = 0
    public private(set) var draftCount = 0

    public var isUsed: Bool { itemCount + trashedItemCount + draftCount > 0 }
}

extension ItemType: WireModel {
    enum Field: String, CaseIterable {
        case slug, name, icon
        case itemCount = "item_count"
        case trashedItemCount = "trashed_item_count"
        case draftCount = "draft_count"
    }

    static let schemas = [WireSchema("jsonapi.ItemTypeView", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = row["id"].text
        slug = try data.needed(Field.slug)
        name = data[Field.name].text
        icon = data[Field.icon].text
        itemCount = data[Field.itemCount].int ?? 0
        trashedItemCount = data[Field.trashedItemCount].int ?? 0
        draftCount = data[Field.draftCount].int ?? 0
    }
}
