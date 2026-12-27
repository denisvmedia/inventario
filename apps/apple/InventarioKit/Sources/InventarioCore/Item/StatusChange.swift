import Foundation

/// The status that an item gets, with what belongs to it.
public struct StatusChange: Sendable, Equatable {
    /// The most code points that the server takes for a note.
    public static let longestNote = 1024

    /// Why the change cannot be sent yet.
    public enum Problem: Sendable, Equatable {
        /// The sale price is no amount.
        case price
        /// The server takes no sale without a price for an item that was in use.
        case missingPrice
    }

    /// The status that the item has now.
    private let before: ItemStatus?
    /// Nil while the item has a status that this version does not know, and the person has chosen no other one.
    public var status: ItemStatus?
    /// The day of the sale, of the loss and so on.
    public var date: Day
    public var note: String {
        didSet { note = note.cut(to: Self.longestNote) }
    }
    /// The sale price as it was typed.
    public var price: String

    /// Starts with what the item has.
    public init(of item: Item, today: Day) {
        before = item.summary.status
        status = item.summary.status
        date = item.statusDate ?? today
        note = item.statusNote
        price = item.salePrice.map { "\($0)" } ?? ""
    }

    /// Whether the status has a date and a note.
    public var hasDetails: Bool { status != nil && status != .inUse }
    public var hasPrice: Bool { status == .sold }
    /// Whether the price cannot be left out.
    public var needsPrice: Bool { hasPrice && before == .inUse }

    public var problem: Problem? {
        guard hasPrice else { return nil }
        if price.isBlank { return needsPrice ? .missingPrice : nil }
        return Amount(price) == nil ? .price : nil
    }

    /// The record `current` of the item with the new status. Everything else goes back as it came, also what this
    /// version does not know: the server clears a field that is missing.
    func applied(to current: JSONObject) -> JSONObject {
        guard let status else { return current }
        var record = current
        record["status"] = .text(status.rawValue)
        record["status_date"] = hasDetails ? .text(date.text) : .null
        record["status_note"] = .text(hasDetails ? note.trimmed.cut(to: Self.longestNote) : "")
        record["sale_price"] = hasPrice ? Amount(price).map { .text($0.sent) } ?? .null : .null
        return record
    }
}
