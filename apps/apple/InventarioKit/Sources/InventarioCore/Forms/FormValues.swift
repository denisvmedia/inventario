import Foundation

/// What a person has entered for an item. A field has its text the way it was typed until the item is saved.
///
/// The device keeps it, also over an update of the app. So a property that is added later has to be optional.
public struct FormValues: Sendable, Equatable, Codable {
    static let mostDigitsOfQuantity = 9

    /// The most code points that the server takes.
    private enum Limit {
        static let name = 255
        static let maker = 100
        static let shortName = 40
        static let warrantyNotes = 1000
    }

    public var name = "" { didSet { name = name.cut(to: Limit.name) } }
    /// The slug of the item type.
    public var type = ""
    public var quantity = "1" {
        didSet { quantity = quantity.only(Self.mostDigitsOfQuantity) { ("0"..."9").contains($0) } }
    }
    /// The id of the area. Blank for an item without a place.
    public var area = ""
    public var brand = "" { didSet { brand = brand.cut(to: Limit.maker) } }
    public var model = "" { didSet { model = model.cut(to: Limit.maker) } }
    public var serial = ""
    public var notes = ""
    /// The slugs of the tags. A tag that is new has the text that was typed, and the server makes its slug.
    public var tags: [String] = []
    /// By the ids of the fields.
    public var custom: [CustomField.ID: CustomEntry] = [:]

    public var price = "" {
        didSet {
            price = String(price.prefix(20))
            if price != oldValue { isPriceDrafted = false }
        }
    }
    public var currency = "" {
        didSet { currency = currency.uppercased().only(3) { ("A"..."Z").contains($0) } }
    }
    /// What the item is worth now, in the currency of the inventory.
    public var value = "" {
        didSet {
            value = String(value.prefix(20))
            if value != oldValue { isValueDrafted = false }
        }
    }
    /// A day as the server writes it, or what a draft has in its place.
    public var purchased = ""
    /// The id of the seller, or blank.
    public var seller = ""
    /// A day, as `purchased` is one.
    public var warranty = ""
    public var warrantyNotes = "" { didSet { warrantyNotes = warrantyNotes.cut(to: Limit.warrantyNotes) } }

    /// Blank while it follows the name.
    public var shortName = "" { didSet { shortName = shortName.cut(to: Limit.shortName) } }
    /// One in a line, as the two after it.
    public var moreSerials = ""
    public var partNumbers = ""
    public var webLinks = ""

    /// Whether the price is still the one that a draft came with. Nobody has checked it.
    private(set) var isPriceDrafted = false
    private(set) var isValueDrafted = false

    public init() {}

    /// `record` has the fields of an item, or the values of a draft.
    init(_ record: JSONObject, currency usual: String, isDraft: Bool = false) {
        let record = JSONValue.object(record)
        func text(_ name: String) -> String { record[name].text }
        func lines(_ name: String) -> String {
            record[name].texts.filter { !$0.isBlank }.joined(separator: "\n")
        }
        func day(_ name: String) -> String { Day(text(name), in: .current)?.text ?? text(name) }
        name = text("name")
        type = text("type")
        quantity = String(record["count"].int ?? 1)
        area = text("area_id")
        brand = text("brand")
        model = text("model")
        serial = text("serial_number")
        notes = text("comments")
        tags = record["tags"].texts.filter { !$0.isBlank }
        record["custom_fields"].object.forEach { custom[$0] = .value($1) }
        price = text("original_price")
        currency = text("original_price_currency").isBlank ? usual : text("original_price_currency")
        value = text("current_price")
        purchased = day("purchase_date")
        seller = text("seller_id")
        warranty = day("warranty_expires_at")
        warrantyNotes = text("warranty_notes")
        shortName = text("short_name") == ItemFields.shortName(of: name) ? "" : text("short_name")
        moreSerials = lines("extra_serial_numbers")
        partNumbers = lines("part_numbers")
        webLinks = ItemFields.webLinks(in: record).joined(separator: "\n")
        isPriceDrafted = isDraft
        isValueDrafted = isDraft
    }

    /// The number of pieces. Nil for a text that is none, and for zero.
    var count: Int? { Int(quantity).flatMap { $0 > 0 ? $0 : nil } }
    /// The server keeps a warranty only for a single piece.
    public var hasWarranty: Bool { count ?? 1 == 1 }

    /// Whether a field that the form shows only on request has something in it.
    public var hasPurchase: Bool { ![price, value, purchased, warranty, seller].allSatisfy(\.isBlank) }
    public var hasMore: Bool { ![shortName, moreSerials, partNumbers, webLinks].allSatisfy(\.isBlank) }

    // MARK: - What is sent

    /// The values of the custom fields as the server gets them.
    func customValues(in context: FormContext) -> JSONObject {
        var values = JSONObject()
        for (id, entry) in custom.sorted(by: { $0.key < $1.key }) {
            values[id] = entry.sent(of: context.field(id), currency: context.currency)
        }
        return values
    }

    /// `keepsConversion` says that the price is still the one that the stored conversion belongs to.
    func fields(in context: FormContext, keepsConversion: Bool) -> ItemFields {
        var fields = ItemFields()
        fields.name = name
        fields.brand = brand
        fields.model = model
        fields.serial = serial
        fields.comments = notes
        fields.area = area.isBlank ? nil : area
        fields.type = type.isBlank ? nil : type
        fields.count = count
        var purchase = ItemFields.Purchase()
        purchase.price = price.asNumber(isDrafted: isPriceDrafted)
        purchase.currency = currency
        purchase.value = value.asNumber(isDrafted: isValueDrafted)
        purchase.date = purchased
        purchase.warranty = warranty
        purchase.keepsConversion = keepsConversion
        fields.purchase = purchase
        var more = ItemFields.More()
        more.shortName = shortName.trimmed
        more.tags = tags
        more.seller = seller
        more.warrantyNotes = hasWarranty ? warrantyNotes.trimmed : ""
        more.serials = moreSerials.entries
        more.partNumbers = partNumbers.entries
        more.urls = webLinks.entries
        more.custom = customValues(in: context)
        fields.more = more
        return fields
    }
}

extension String {
    /// The lines with something in them, each once.
    var entries: [String] {
        var seen: Set<String> = []
        return components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The first `limit` characters that `isWanted`.
    fileprivate func only(_ limit: Int, _ isWanted: (Character) -> Bool) -> String {
        String(filter(isWanted).prefix(limit))
    }
}
