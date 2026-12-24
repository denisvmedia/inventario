import Foundation

/// The prices of an item. The server sends them as texts, and a blank one is unknown.
public struct ItemPrices: Sendable, Hashable {
    /// What the item cost, in `currency`.
    public let purchase: Decimal?
    public let currency: String
    /// What it cost, in the currency of its inventory.
    public let converted: Decimal?
    /// What it is worth now, in the currency of its inventory.
    public let current: Decimal?

    /// What the item cost in the currency of its inventory, or nil when that is unknown. Unknown is not zero.
    public func cost(in inventory: String) -> Decimal? {
        currency.caseInsensitiveCompare(inventory) == .orderedSame ? purchase : converted
    }

    /// The current value, else what the item cost. The totals of the server follow the same rule.
    public func worth(in inventory: String) -> Decimal? {
        current ?? cost(in: inventory)
    }
}

extension ItemPrices: WireModel {
    enum Field: String, CaseIterable {
        case purchase = "original_price"
        case currency = "original_price_currency"
        case converted = "converted_original_price"
        case current = "current_price"
    }

    static let schemas = [WireSchema("models.Commodity", Field.allCases)]

    init(_ data: JSONValue) {
        func price(_ field: Field) -> Decimal? { JSONNumber(text: data[field].text)?.decimal }
        purchase = price(.purchase)
        currency = data[Field.currency].text
        converted = price(.converted)
        current = price(.current)
    }
}
