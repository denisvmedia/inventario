import Foundation

/// One change in the history of an item.
public struct ItemEvent: Sendable, Equatable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case created, updated, moved, returned, deleted, restored
        case statusChanged = "status_changed"
        case priceChanged = "price_changed"
        case coverChanged = "cover_changed"
        case lentOut = "lent_out"
        case loanUpdated = "loan_updated"
        case loanReminderSent = "loan_reminder_sent"
        case sentForService = "sent_for_service"
        case backFromService = "back_from_service"
        case serviceUpdated = "service_updated"
        case groupMoved = "group_moved"
    }

    /// What the item or the record was before the change, or is after it. An event has only what its kind is about.
    public struct State: Sendable, Equatable {
        public let status: ItemStatus?
        /// Nil for an item without a place.
        public let area: Area.ID?
        public let prices: ItemPrices
        public let borrower: String
        public let provider: String
    }

    public let id: String
    /// Nil for a kind that this version does not know.
    public let kind: Kind?
    public let moment: Date?
    /// Nil when there was nothing before the change.
    public let before: State?
    public let after: State?
    public let note: String
    /// The name of the person, or their email address. Blank when the person is gone.
    public let actor: String
}

extension ItemEvent: WireModel {
    enum Field: String, CaseIterable {
        case kind, before, after, note, meta
        case moment = "occurred_at"
    }

    enum MetaField: String, CaseIterable {
        case actor
    }

    enum ActorField: String, CaseIterable {
        case name, email
    }

    enum PageField: String, CaseIterable {
        case total
    }

    static let schemas = [
        WireSchema("jsonapi.CommodityEventListItem", Field.allCases),
        WireSchema("jsonapi.CommodityEventListItemMeta", MetaField.allCases),
        WireSchema("jsonapi.CommodityEventActor", ActorField.allCases),
        WireSchema("jsonapi.CommodityEventsMeta", PageField.allCases)
    ]

    /// The fields are in the row itself.
    init(_ row: JSONValue) throws(Failure) {
        id = try row.needed("id")
        kind = Kind(rawValue: row[Field.kind].text)
        moment = Date(moment: row[Field.moment].text)
        before = State(row[Field.before])
        after = State(row[Field.after])
        note = row[Field.note].text
        let actor = row[Field.meta][MetaField.actor]
        let name = actor[ActorField.name].text
        self.actor = name.isBlank ? actor[ActorField.email].text : name
    }
}

extension ItemEvent.State {
    /// The server describes the content of a state in words only, so no definition in swagger has these names.
    init?(_ data: JSONValue) {
        guard case .object = data else { return nil }
        status = ItemStatus(rawValue: data["status"].text)
        let place = data["area_id"].text
        area = place.isBlank ? nil : place
        prices = ItemPrices(data)
        borrower = data["borrower_name"].text
        provider = data["provider_name"].text
    }
}
