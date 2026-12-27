/// A field of the form for an item.
public enum FormField: Sendable, Hashable, Codable {
    case name, type, quantity, area, brand, model, serial, notes, tags
    case custom(CustomField.ID)
    /// The currency of an amount among the custom fields.
    case customCurrency(CustomField.ID)
    case price, currency, value, purchased, seller, warranty, warrantyNotes
    case shortName, moreSerials, partNumbers, webLinks
}

/// Why an item cannot be saved yet, at one of its fields.
public enum FormProblem: Sendable, Equatable {
    case name, type, quantity
    /// `limits` are those of `CustomFieldKind.limits`.
    case value(FieldProblem, limits: [Int] = [])
    /// The price is in another currency, and nothing tells what the item is worth in the one of the inventory.
    case valueNeeded
}

/// What a form has to know about its inventory.
public struct FormContext: Sendable {
    /// The currency of the inventory.
    public let currency: String
    public let types: [ItemType]
    public let fields: [CustomField]

    public init(currency: String, types: [ItemType], fields: [CustomField]) {
        self.currency = currency
        self.types = types
        self.fields = fields
    }

    func field(_ id: CustomField.ID) -> CustomField? { fields.first { $0.id == id } }
}
