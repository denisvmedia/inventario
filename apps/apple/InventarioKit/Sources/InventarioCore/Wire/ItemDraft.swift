/// An unfinished item that the server keeps in the inbox.
public struct ItemDraft: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    /// Goes up with every change. A change names the one that it is based on.
    let revision: Int
    /// The item that it has become.
    let item: Item.ID?
    /// Empty once it has become an item.
    var values: JSONObject
}

extension ItemDraft: WireModel {
    enum Field: String, CaseIterable {
        case revision, values
        case item = "promoted_commodity_id"
    }

    static let schemas = [WireSchema("jsonapi.CommodityDraftView", Field.allCases)]

    /// `answer` is the one about a single draft.
    init(_ answer: JSONValue) throws(Failure) {
        let row = answer["data"], data = row["attributes"]
        id = try row.needed("id")
        guard let revision = data[Field.revision].int else { throw .unexpected }
        self.revision = revision
        item = data[Field.item].text.isBlank ? nil : data[Field.item].text
        values = data[Field.values].object
    }
}
