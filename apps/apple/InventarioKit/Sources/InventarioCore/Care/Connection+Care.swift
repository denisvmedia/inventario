import Foundation

extension CareKind {
    struct Operations {
        let list: APIOperation
        let add: APIOperation
        let change: APIOperation
        let delete: APIOperation
        /// Nil for a kind that has no end.
        let finish: APIOperation?
    }

    var operations: Operations {
        switch self {
        case .loans:
            Operations(
                list: Care.loans, add: Care.addLoan, change: Care.changeLoan, delete: Care.deleteLoan,
                finish: Care.returnLoan
            )
        case .services:
            Operations(
                list: Care.services, add: Care.addService, change: Care.changeService, delete: Care.deleteService,
                finish: Care.returnService
            )
        case .reminders:
            Operations(
                list: Care.reminders, add: Care.addReminder, change: Care.changeReminder,
                delete: Care.deleteReminder, finish: nil
            )
        case .maintenance:
            Operations(
                list: Care.schedules, add: Care.addSchedule, change: Care.changeSchedule,
                delete: Care.deleteSchedule, finish: Care.finishSchedule
            )
        case .supplies:
            Operations(
                list: Care.supplies, add: Care.addSupply, change: Care.changeSupply, delete: Care.deleteSupply,
                finish: nil
            )
        }
    }

    /// The type of the records in a request.
    var type: String {
        switch self {
        case .loans: "commodity_loans"
        case .services: "commodity_services"
        case .reminders: "commodity_reminders"
        case .maintenance: "maintenance_schedules"
        case .supplies: "commodity_supply_links"
        }
    }

    /// Whether a person can say that it is over, or done for now.
    public var canFinish: Bool { operations.finish != nil }

    /// Whether the server keeps these records only for an entry of one piece.
    public var needsSinglePiece: Bool { self == .loans || self == .services || self == .maintenance }

    /// Whether the item is away during it. The server takes one record at a time for an item, of both kinds together.
    public var isAbsence: Bool { self == .loans || self == .services }
}

extension Connection {
    /// Everything that is recorded about an item, the kinds in their usual order. One failure is that of the whole
    /// answer. A server that knows no reminders has none.
    public func care(ofItem item: Item.ID, in inventory: Inventory) async throws -> [CareRecord] {
        try await withThrowingTaskGroup(of: (CareKind, [CareRecord]).self) { group in
            for kind in CareKind.allCases {
                group.addTask { (kind, try await self.records(kind, ofItem: item, in: inventory)) }
            }
            var found: [CareKind: [CareRecord]] = [:]
            for try await (kind, records) in group { found[kind] = records }
            return CareKind.allCases.flatMap { found[$0] ?? [] }
        }
    }

    private func records(_ kind: CareKind, ofItem item: Item.ID, in inventory: Inventory) async throws -> [CareRecord] {
        do {
            var records: [CareRecord] = []
            for row in try await api(kind.operations.list, inventory.slug, item).rows() {
                records.append(try CareRecord(kind, row))
            }
            return records
        } catch Failure.missing where kind == .reminders {
            return []
        }
    }

    /// Adds a record to an item. `Failure.conflict` for an item that is lent out or in service already.
    public func add(_ fields: CareFields, toItem item: Item.ID, in inventory: Inventory) async throws {
        _ = try await api(
            fields.kind.operations.add, inventory.slug, item, body: body(fields.kind, fields.created)
        )
    }

    /// Sends what the person has changed. Without a change there is no request.
    public func change(
        _ record: CareRecord, to fields: CareFields, ofItem item: Item.ID, in inventory: Inventory
    ) async throws {
        let changes = fields.changes(since: record.fields)
        guard changes.count > 0 else { return }
        try await send(record.kind.operations.change, record, item, inventory, body(record.kind, changes))
    }

    public func delete(_ record: CareRecord, ofItem item: Item.ID, in inventory: Inventory) async throws {
        try await send(record.kind.operations.delete, record, item, inventory)
    }

    /// Says that the item is back, or that the maintenance is done. `Failure.conflict` when the item is back already.
    public func finish(_ finish: CareFinish, ofItem item: Item.ID, in inventory: Inventory) async throws {
        let kind = finish.record.kind
        guard let operation = kind.operations.finish else { throw Failure.unexpected }
        try await send(operation, finish.record, item, inventory, body(kind, finish.sent))
    }

    /// The paths of some records name their item, and the others do not.
    private func send(
        _ operation: APIOperation, _ record: CareRecord, _ item: Item.ID, _ inventory: Inventory,
        _ body: JSONValue? = nil
    ) async throws {
        if operation.path.contains("{commodityID}") {
            _ = try await api(operation, inventory.slug, item, record.id, body: body)
        } else {
            _ = try await api(operation, inventory.slug, record.id, body: body)
        }
    }

    private func body(_ kind: CareKind, _ attributes: JSONObject) -> JSONValue {
        ["data": ["type": .text(kind.type), "attributes": .object(attributes)]]
    }
}

extension Connection {
    /// One page of a list of the Activity tab. The first page has the number 1. `filter` is one of `part.filters`.
    public func entries(
        of part: Activity, _ filter: String, in inventory: Inventory, page: Int
    ) async throws -> Page<ActivityEntry> {
        switch part {
        case .upcoming:
            // This list has no pages.
            let query = [URLQueryItem(name: "days", value: filter), URLQueryItem(name: "include", value: "covers")]
            var entries: [ActivityEntry] = []
            for row in try await api(CareLists.upcoming, inventory.slug, query: query).rows() {
                entries.append(try ActivityEntry(upcoming: row))
            }
            return Page(entries: entries, hasMore: false, total: entries.count)
        case .loans:
            return try await entries(.loans, CareLists.loans, filter, in: inventory, page: page)
        case .services:
            return try await entries(.services, CareLists.services, filter, in: inventory, page: page)
        case .maintenance:
            return try await entries(.maintenance, CareLists.schedules, filter, in: inventory, page: page)
        case .warranties:
            let items = try await items(of: inventory, Activity.warranties(filter), page: page)
            return Page(
                entries: items.entries.map { ActivityEntry($0, state: filter) }, hasMore: items.hasMore,
                total: items.total
            )
        }
    }

    private func entries(
        _ kind: CareKind, _ operation: APIOperation, _ state: String, in inventory: Inventory, page: Int
    ) async throws -> Page<ActivityEntry> {
        var query = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(PageSize.scrolled)),
            URLQueryItem(name: "include", value: "covers")
        ]
        if !state.isEmpty { query.append(URLQueryItem(name: "state", value: state)) }
        let answer = try await api(operation, inventory.slug, query: query)
        let total = answer["meta"][ActivityEntry.MetaField.total].int ?? 0
        var entries: [ActivityEntry] = []
        for row in try answer.rows() { entries.append(try ActivityEntry(kind, row)) }
        return Page(entries: entries, hasMore: page * PageSize.scrolled < total, total: total)
    }
}
