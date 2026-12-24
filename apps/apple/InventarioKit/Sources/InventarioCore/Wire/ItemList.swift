/// The orders of a list of items. The first one is the usual order, by the name.
public enum ItemOrder: String, CaseIterable, Sendable {
    case name = ""
    case nameDescending = "-name"
    case newest = "-registered_date"
    case oldest = "registered_date"
    case mostValuable = "-current_price"
}

/// Something that a complete item has.
public enum ItemGap: String, CaseIterable, Sendable {
    case photo = "no_photo"
    case purchasePrice = "no_purchase_price"
    case purchaseDate = "no_purchase_date"
    case tags = "no_tags"
}
