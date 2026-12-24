/// A type of items. It goes by its short name, the id is only for changing the type itself.
public struct ItemType: Sendable, Hashable {
    public let id: String
    public let slug: String
    public let name: String
    public let icon: String
}

extension ItemType: WireModel {
    enum Field: String, CaseIterable {
        case slug, name, icon
    }

    static let schemas = [WireSchema("jsonapi.ItemTypeView", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = row["id"].text
        slug = try data.needed(Field.slug)
        name = data[Field.name].text
        icon = data[Field.icon].text
    }
}
