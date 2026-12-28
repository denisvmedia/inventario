import Foundation

/// Something in an inventory that waits for a person.
public struct InboxEntry: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable {
        /// An unfinished item.
        case draft
        /// An item that somebody has to look at.
        case item = "commodity"
        /// Files that the server has scanned for items.
        case scan = "intake_session"
    }

    /// The kind and the id of the record. Two kinds could have the same id.
    public let id: String
    /// The id of the draft, the item or the review.
    public let record: String
    /// Nil for a kind that this version does not know.
    public let kind: Kind?
    /// Blank for something without a name. The server has no name for scanned files.
    public let title: String
    /// The slug of the type of an item. Blank for the other kinds.
    public let itemType: String
    /// When a draft was saved, or when files were added.
    public let changed: Date?
}

extension InboxEntry: WireModel {
    enum Field: String, CaseIterable {
        case id, kind, title
        case itemType = "item_type"
        case changed = "updated_at"
    }

    enum MetaField: String, CaseIterable {
        /// The number of entries that the filter keeps.
        case total = "entries"
    }

    static let schemas = [
        WireSchema("jsonapi.InboxEntry", Field.allCases), WireSchema("jsonapi.InboxMeta", MetaField.allCases)
    ]

    /// An entry has its fields in the row itself.
    init(_ row: JSONValue) throws(Failure) {
        let name = try row.needed(Field.kind)
        record = try row.needed(Field.id)
        id = "\(name) \(record)"
        kind = Kind(rawValue: name)
        title = row[Field.title].text.trimmed
        itemType = row[Field.itemType].text
        changed = row[Field.changed].moment
    }
}
