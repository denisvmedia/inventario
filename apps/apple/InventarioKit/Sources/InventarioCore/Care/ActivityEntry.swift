import Foundation

/// A line in a list of the Activity tab: something that happens to one item.
public struct ActivityEntry: Sendable, Equatable, Identifiable {
    /// The item, as far as these lists know it.
    public struct Subject: Sendable, Hashable {
        public let id: ListedItem.ID
        public let name: String
        /// The slug of its type.
        public let type: String
        public let cover: ItemCover?
    }

    public enum Event: Sendable, Equatable {
        case record(CareRecord)
        /// Nil when only the end of the warranty is known.
        case warranty(WarrantyState?)
        /// Something that this version does not know, with its title.
        case other(String)
    }

    public let id: String
    public let item: Subject
    public let event: Event
    /// When it is due, or when it has ended.
    public let day: Day?

    public var record: CareRecord? { if case .record(let record) = event { record } else { nil } }

    public func isLate(on today: Day) -> Bool { record?.isLate(on: today) ?? false }
}

extension Activity {
    /// The section of the inventory that this list belongs to.
    public var section: InventorySection {
        switch self {
        case .upcoming: .upcoming
        case .loans, .services: .loans
        case .maintenance: .maintenance
        case .warranties: .warranties
        }
    }

    /// The lists of an inventory that hides some of its sections. One list always stays.
    public static func shown(hiding hidden: Set<InventorySection>) -> [Activity] {
        let shown = allCases.filter { !hidden.contains($0.section) }
        return shown.isEmpty ? [.loans] : shown
    }

    /// The kind of record that a new entry of the list is. A warranty is a part of the item.
    public var newKind: CareKind? {
        switch self {
        case .upcoming: .reminders
        case .loans: .loans
        case .services: .services
        case .maintenance: .maintenance
        case .warranties: nil
        }
    }

    /// The items whose warranty is in this state, the one that ends first at the top.
    static func warranties(_ state: String) -> CatalogQuery {
        CatalogQuery {
            $0.warranty = state
            $0.sort = "warranty_expires_at"
        }
    }
}

// MARK: - Reading

extension ActivityEntry.Subject: WireModel {
    enum Field: String, CaseIterable {
        case id, name, type, cover
    }

    static let schemas = [
        WireSchema("jsonapi.LoanCommodityRef", Field.allCases),
        WireSchema("jsonapi.ServiceCommodityRef", Field.allCases),
        WireSchema("jsonapi.MaintenanceCommodityRef", Field.allCases)
    ]

    /// `row` names the item of a record, also when it says nothing else about it.
    init(_ row: JSONValue) throws(Failure) {
        let data = row["commodity"]
        id = try data[Field.id].text.isEmpty ? row.needed("commodity_id") : data[Field.id].text
        name = data[Field.name].text
        type = data[Field.type].text
        cover = ItemCover(data[Field.cover])
    }
}

extension ActivityEntry: WireModel {
    enum Field: String, CaseIterable {
        case kind, title, date
        case source = "source_id"
    }

    enum MetaField: String, CaseIterable {
        case total
    }

    static let schemas = [
        WireSchema("jsonapi.UpcomingItem", Field.allCases),
        WireSchema("jsonapi.CommodityLoansMeta", MetaField.allCases),
        WireSchema("jsonapi.CommodityServicesMeta", MetaField.allCases),
        WireSchema("jsonapi.MaintenanceSchedulesMeta", MetaField.allCases)
    ]

    /// A row of the list of one kind.
    init(_ kind: CareKind, _ row: JSONValue) throws(Failure) {
        let record = try CareRecord(kind, row)
        id = record.id
        item = try Subject(row)
        event = .record(record)
        day = record.finished ?? record.due
    }

    /// A row of the list of everything that comes next.
    init(upcoming row: JSONValue) throws(Failure) {
        let (kind, title) = (row[Field.kind].text, row[Field.title].text)
        let source = try row.needed(Field.source)
        id = "\(kind) \(source)"
        item = try Subject(row)
        let day = Day(row[Field.date].text, in: .current)
        self.day = day
        event = switch kind {
        case "loan": .record(CareRecord(.loans, id: source, name: title, due: day))
        case "maintenance": .record(CareRecord(.maintenance, id: source, name: title, due: day))
        case "reminder": .record(CareRecord(.reminders, id: source, name: title, due: day))
        case "warranty": .warranty(nil)
        default: .other(title)
        }
    }

    /// The warranty of an item.
    init(_ item: ListedItem, state: String) {
        id = item.id
        self.item = Subject(id: item.id, name: item.name, type: item.type, cover: item.cover)
        event = .warranty(WarrantyState(rawValue: state))
        day = item.warrantyExpiry
    }
}
