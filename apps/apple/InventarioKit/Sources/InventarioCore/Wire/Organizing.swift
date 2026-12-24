public enum TagColor: String, CaseIterable, Sendable {
    case muted, red, orange, amber, green, blue
}

/// The kinds of the fields that an inventory adds to its items.
public enum CustomFieldKind: String, CaseIterable, Sendable {
    case text
    case longText = "long_text"
    case number, date, boolean, select, url, money
    case itemLink = "item_link"
}
