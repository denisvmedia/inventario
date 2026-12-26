import Foundation

/// What a form knows about an item. The parts that are nil are not in the form, and a change keeps them.
public struct ItemFields: Sendable {
    /// Prices are plain decimal texts. A blank value clears the field on the server.
    public struct Purchase: Sendable {
        public var price = ""
        public var currency = ""
        public var value = ""
        public var date = ""
        public var warranty = ""
        /// Whether the price is still the one that the stored conversion belongs to.
        public var keepsConversion = false

        public init() {}
    }

    /// The lists replace the stored ones. A custom field that is null is cleared.
    public struct More: Sendable {
        public var shortName = ""
        public var tags: [String] = []
        public var seller = ""
        public var warrantyNotes = ""
        public var serials: [String] = []
        public var partNumbers: [String] = []
        public var urls: [String] = []
        public var custom = JSONObject()

        public init() {}
    }

    public var name = ""
    public var brand = ""
    public var model = ""
    public var serial = ""
    public var comments = ""
    public var area: String?
    public var type: String?
    public var count: Int?
    public var purchase: Purchase?
    public var more: More?

    public init() {}
}

extension ItemFields: WireModel {
    static let schemas = [WireSchema("models.Commodity", names: writable + form)]

    /// The fields that every form has.
    private static let form = ["name", "brand", "model", "serial_number", "comments", "area_id"]

    /// The fields that a change sends back as they came although the form does not show them. The server clears a
    /// field that is missing.
    public static let writable = [
        "short_name", "type", "status", "count", "purchase_date", "original_price", "original_price_currency",
        "converted_original_price", "current_price", "sale_price", "status_date", "status_note", "warranty_expires_at",
        "warranty_notes", "seller_id", "tags", "urls", "extra_serial_numbers", "part_numbers", "custom_fields", "draft",
        "cover_file_id"
    ]

    /// The most code points that the server takes for a short name.
    private static let shortNameLimit = 40

    /// The start of the name, for an item without a short name of its own.
    static func shortName(of name: String) -> String { name.trimmed.cut(to: shortNameLimit) }

    /// The record `current` of an item with what the form has. Everything else goes back as it came, also what this
    /// version does not know: the server clears a field that is missing.
    func applied(toWhole current: JSONObject) -> JSONObject {
        var record = current
        edit(of: current).forEach { record[$0] = $1 }
        return record
    }

    /// The fields of a change of the item `current` that this version knows.
    public func edit(of current: JSONObject) -> JSONObject {
        var target = JSONObject()
        for name in Self.writable { target[name] = current[name] }
        return applied(to: target)
    }

    /// What a new item sends. It takes over what its draft has.
    public func new(type: String, currency: String, draft: JSONObject = JSONObject()) -> JSONObject {
        var target: JSONObject = [
            "type": .text(type), "status": .text(ItemStatus.inUse.rawValue), "count": 1,
            "original_price_currency": .text(currency)
        ]
        for name in Self.writable where name != "draft" {
            guard let value = draft[name], !value.isNull else { continue }
            // The web form saves an empty text for each field that was left empty.
            if case .text(let text) = value, text.isBlank { continue }
            target[name] = value
        }
        return applied(to: target)
    }

    /// What a draft keeps. It has no fields without a value.
    public func draft(type: String, existing: JSONObject = JSONObject()) -> JSONObject {
        var target = existing
        target["type"] = .text(type)
        target = applied(to: target)
        if case .object(let custom) = target["custom_fields"] {
            target["custom_fields"] = .object(custom.filter { !$1.isNull })
        }
        return target.filter { !$1.isNull }
    }

    private func applied(to target: JSONObject) -> JSONObject {
        var target = target
        let name = name.trimmed
        target["name"] = .text(name)
        if target["short_name"]?.text.isBlank ?? true { target["short_name"] = .text(Self.shortName(of: name)) }
        target["brand"] = .text(brand.trimmed)
        target["model"] = .text(model.trimmed)
        target["serial_number"] = .text(serial.trimmed)
        target["comments"] = .text(comments.trimmed)
        target["area_id"] = area.map(JSONValue.text) ?? .null
        if let type { target["type"] = .text(type) }
        if let count { target["count"] = .number(JSONNumber(count)) }
        if let purchase { apply(purchase, to: &target) }
        if let more { apply(more, to: &target) }
        return target
    }

    private func apply(_ purchase: Purchase, to target: inout JSONObject) {
        target["original_price"] = JSONValue(orNull: purchase.price.trimmed)
        if !purchase.currency.isBlank { target["original_price_currency"] = .text(purchase.currency.trimmed) }
        if !purchase.keepsConversion { target["converted_original_price"] = .null }
        target["current_price"] = JSONValue(orNull: purchase.value.trimmed)
        target["purchase_date"] = JSONValue(orNull: purchase.date.trimmed)
        // The server keeps a warranty only for a single piece.
        target["warranty_expires_at"] = count ?? 1 > 1 ? .null : JSONValue(orNull: purchase.warranty.trimmed)
    }

    private func apply(_ more: More, to target: inout JSONObject) {
        target["short_name"] = .text(more.shortName.isBlank ? Self.shortName(of: name) : more.shortName)
        target["tags"] = JSONValue(more.tags)
        target["seller_id"] = JSONValue(orNull: more.seller)
        target["warranty_notes"] = .text(more.warrantyNotes)
        target["extra_serial_numbers"] = JSONValue(more.serials)
        target["part_numbers"] = JSONValue(more.partNumbers)
        target["urls"] = JSONValue(more.urls)
        target["custom_fields"] = .object(more.custom)
    }

    /// The web links of an item. The server keeps them as a text with one in a line, and accepts them as a list.
    public static func webLinks(in item: JSONValue) -> [String] {
        let urls = item["urls"]
        let lines = if case .list = urls { urls.texts } else { urls.text.components(separatedBy: .newlines) }
        return lines.filter { !$0.isBlank }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
