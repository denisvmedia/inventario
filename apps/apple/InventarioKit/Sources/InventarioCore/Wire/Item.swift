import Foundation

/// Everything that is recorded about an item, except its files.
public struct Item: Sendable, Equatable, Identifiable {
    /// The item that a custom field leads to.
    public struct Linked: Sendable, Hashable {
        public let name: String
        /// An item in Trash has no page.
        public let isInTrash: Bool
    }

    /// What a list shows of it, too.
    public let summary: ListedItem
    /// Goes up with every change. A change names the one that it is based on.
    public let revision: Int?
    public let brand: String
    public let model: String
    public let count: Int
    public let statusDate: Day?
    public let statusNote: String
    /// In the currency that the item was bought in.
    public let salePrice: Decimal?
    public let purchaseDate: Day?
    public let warrantyNotes: String
    /// The serial number and the further ones.
    public let serials: [String]
    public let partNumbers: [String]
    /// The id of the seller, or blank.
    public let seller: String
    /// The slugs of the tags.
    public let tags: [String]
    public let webLinks: [String]
    /// The values of the custom fields by the ids of the fields.
    public let customValues: JSONObject
    /// The items that the values of custom fields name, by their ids.
    public let linkedItems: [ListedItem.ID: Linked]
    public let notes: String

    public var id: String { summary.id }
    public var name: String { summary.name }
}

extension Item: WireModel {
    enum Field: String, CaseIterable {
        case revision, brand, model, count, tags, comments, urls
        case statusDate = "status_date"
        case statusNote = "status_note"
        case salePrice = "sale_price"
        case purchaseDate = "purchase_date"
        case warrantyNotes = "warranty_notes"
        case serial = "serial_number"
        case furtherSerials = "extra_serial_numbers"
        case partNumbers = "part_numbers"
        case seller = "seller_id"
        case customValues = "custom_fields"
    }

    enum MetaField: String, CaseIterable {
        case cover
        case linkedItems = "linked_items"
    }

    static let schemas = [
        WireSchema("models.Commodity", Field.allCases), WireSchema("jsonapi.CommodityResponseMeta", MetaField.allCases)
    ] + Linked.schemas

    /// `answer` is the one about a single item.
    init(_ answer: JSONValue) throws(Failure) {
        let (row, meta) = (answer["data"], answer["meta"])
        let id = try row.needed("id")
        summary = try ListedItem(row, covers: .object([id: meta[MetaField.cover]]))
        let data = row["attributes"]
        func day(_ field: Field) -> Day? { Day(data[field].text, in: .current) }
        func texts(_ field: Field) -> [String] { data[field].texts.filter { !$0.isBlank } }
        revision = data[Field.revision].int
        brand = data[Field.brand].text
        model = data[Field.model].text
        count = data[Field.count].int ?? 1
        statusDate = day(.statusDate)
        statusNote = data[Field.statusNote].text
        salePrice = JSONNumber(text: data[Field.salePrice].text)?.decimal
        purchaseDate = day(.purchaseDate)
        warrantyNotes = data[Field.warrantyNotes].text
        serials = [data[Field.serial].text].filter { !$0.isBlank } + texts(.furtherSerials)
        partNumbers = texts(.partNumbers)
        seller = data[Field.seller].text
        tags = texts(.tags)
        webLinks = ItemFields.webLinks(in: data)
        customValues = data[Field.customValues].object
        notes = data[Field.comments].text
        var linked: [ListedItem.ID: Linked] = [:]
        meta[MetaField.linkedItems].object.forEach { linked[$0] = Linked($1) }
        linkedItems = linked
    }
}

extension Item.Linked: WireModel {
    enum Field: String, CaseIterable {
        case name
        case isInTrash = "trashed"
    }

    static let schemas = [WireSchema("jsonapi.LinkedItemSummary", Field.allCases)]

    init(_ data: JSONValue) {
        name = data[Field.name].text
        isInTrash = data[Field.isInTrash].flag ?? false
    }
}
