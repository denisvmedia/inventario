/// The status of several items. A sale needs a price for one item.
public struct BulkStatus: Sendable, Equatable {
    public static let choices = ItemStatus.allCases.filter { $0 != .sold }
    public static let longestNote = 1_000

    public var value: ItemStatus = .inUse
    public var date: Day
    public var note = "" {
        didSet { note = note.cut(to: Self.longestNote) }
    }

    public init(today: Day) {
        date = today
    }

    var fields: JSONValue {
        var status: JSONObject = ["value": .text(value.rawValue)]
        if value != .inUse {
            status["date"] = .text(date.text)
            if !note.isBlank { status["note"] = .text(note.trimmed) }
        }
        return .object(status)
    }
}

/// One change to every item in the selection.
public enum ItemChange: Sendable {
    case area(Area.ID?)
    case inventory(Inventory, area: Area.ID?)
    case type(String)
    case status(BulkStatus)
    case tags(add: [String], remove: [String])
    case trash

    public var closesItem: Bool {
        switch self {
        case .inventory, .trash: true
        default: false
        }
    }
}

extension Connection {
    public func apply(_ task: ItemChange, to items: [ListedItem.ID], in inventory: Inventory) async -> ChangeResult {
        let operation: APIOperation
        let fields: JSONObject
        switch task {
        case .area(let area):
            operation = Items.moveSeveral
            fields = ["area_id": area.map(JSONValue.text) ?? .null]
        case .inventory(let target, let area):
            operation = Items.moveToInventory
            fields = [
                "target_group": .text(target.slug), "expected_currency": .text(target.currency),
                "area_id": area.map(JSONValue.text) ?? .null
            ]
        case .type(let slug):
            operation = Items.changeSeveral
            fields = ["patch": ["type": .text(slug)]]
        case .status(let status):
            guard BulkStatus.choices.contains(status.value) else { return ChangeResult(failure: .unexpected) }
            operation = Items.changeSeveral
            fields = ["patch": ["status": status.fields]]
        case .tags(let added, let removed):
            operation = Items.changeSeveral
            fields = ["patch": ["tags": ["add": JSONValue(added), "remove": JSONValue(removed)]]]
        case .trash:
            operation = Items.trashSeveral
            fields = [:]
        }
        return await change(items, "commodities", with: operation, in: inventory, fields)
    }
}
