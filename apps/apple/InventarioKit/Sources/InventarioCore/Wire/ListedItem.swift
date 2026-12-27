/// An item as a list shows it.
public struct ListedItem: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    /// The number on its label, such as `A-0042`. Blank when it has none.
    public let assetID: String
    /// Nil for a status that this version does not know.
    public let status: ItemStatus?
    /// The slug of its type.
    public let type: String
    /// Nil for an item without a place.
    public let area: Area.ID?
    public let isDraft: Bool
    public let warrantyExpiry: Day?
    public let prices: ItemPrices
    public let cover: ItemCover?

    public func warranty(on day: Day) -> WarrantyState? {
        WarrantyState(expiry: warrantyExpiry, status: status, isDraft: isDraft, today: day)
    }
}

extension ListedItem: WireModel {
    enum Field: String, CaseIterable {
        case name, status, type
        case assetNumber = "asset_number"
        case area = "area_id"
        case isDraft = "draft"
        case warrantyExpiry = "warranty_expires_at"
    }

    enum MetaField: String, CaseIterable {
        case total = "commodities"
        case pages = "total_pages"
        case covers
    }

    static let schemas = [
        WireSchema("models.Commodity", Field.allCases), WireSchema("jsonapi.CommoditiesMeta", MetaField.allCases)
    ]

    /// `covers` has the pictures of a whole answer.
    init(_ row: JSONValue, covers: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        name = data[Field.name].text
        let number = data[Field.assetNumber].int ?? 0
        let digits = String(number)
        assetID = number > 0 ? "A-" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits : ""
        status = ItemStatus(rawValue: data[Field.status].text)
        type = data[Field.type].text
        let place = data[Field.area].text
        area = place.isBlank ? nil : place
        isDraft = data[Field.isDraft].flag ?? false
        warrantyExpiry = Day(data[Field.warrantyExpiry].text)
        prices = ItemPrices(data)
        cover = ItemCover(covers[id])
    }
}
