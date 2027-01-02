import InventarioCore
import SwiftUI

/// What needs attention on an item.
nonisolated struct ItemMark: Hashable {
    let text: LocalizedStringResource
    let isWarning: Bool

    static func == (left: ItemMark, right: ItemMark) -> Bool {
        left.text.key == right.text.key && left.isWarning == right.isWarning
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(text.key)
    }

    /// The marks of an item, the most urgent one first.
    @MainActor
    static func of(_ item: ListedItem, _ activity: ItemActivity?, today: Day) -> [ItemMark] {
        var marks: [ItemMark] = []
        if let status = item.status, status != .inUse { marks.append(ItemMark(text: status.label, isWarning: false)) }
        if activity?.isLent == true { marks.append(ItemMark(text: .Items.lentOut, isWarning: false)) }
        if activity?.isInService == true { marks.append(ItemMark(text: .Items.inService, isWarning: false)) }
        if let state = item.warranty(on: today), state != .active {
            marks.append(ItemMark(text: state.label, isWarning: true))
        }
        return marks
    }
}

/// Everything that a row, a card or a tile shows. Two equal ones look the same, so a row is drawn again only when
/// something in it has changed.
nonisolated struct ItemLook: Hashable {
    let id: ListedItem.ID
    let name: String
    /// Nil when the page around the list already says where the items are.
    let place: String?
    /// The place for VoiceOver, which can come to an item without its heading.
    var spokenPlace: String?
    let assetID: String
    /// Nil for an item without a value.
    let value: String?
    let marks: [ItemMark]
    let cover: ItemCover?
    let symbol: String

    /// What VoiceOver says.
    var spoken: String {
        let texts = [name, place ?? spokenPlace, assetID, value].compactMap { $0 }
            + marks.map { String(localized: $0.text) }
        return texts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Makes the looks of the items in one list. It has the names of the inventory at hand, so that a row does not have to
/// search for them.
struct ItemLooks {
    let places: [Area.ID: String]
    let symbols: [String: String]
    let currency: String
    let today: Day

    /// `start` is what the list was opened for. In an area no item names it, and in a location none names that. In
    /// groups the heading has the place.
    init(
        _ workspace: Workspace, start: CatalogQuery = CatalogQuery(), isGrouped: Bool = false, today: Day = .today()
    ) {
        let isShort = !workspace.hasSeveralLocations || !start.location.isEmpty
        let locations = Dictionary(workspace.locations.map { ($0.id, $0.name) }) { first, _ in first }
        let areas = start.area.isEmpty ? workspace.areas : []
        isInGroups = isGrouped
        places = Dictionary(
            areas.map { area in
                let location = isShort ? nil : locations[area.location]
                return (area.id, location.map { "\($0) / \(area.name)" } ?? area.name)
            }
        ) { first, _ in first }
        symbols = Dictionary(workspace.itemTypes.map { ($0.slug, $0.symbol) }) { first, _ in first }
        currency = workspace.inventory.currency
        self.today = today
        isPlaceKnown = !start.area.isEmpty || !start.location.isEmpty
    }

    private let isPlaceKnown: Bool
    private let isInGroups: Bool

    func look(of item: ListedItem, _ activity: ItemActivity? = nil) -> ItemLook {
        let place = place(of: item)
        return ItemLook(
            id: item.id, name: item.name, place: isInGroups ? nil : place, spokenPlace: isInGroups ? place : nil,
            assetID: item.assetID, value: value(of: item),
            marks: ItemMark.of(item, activity, today: today), cover: item.cover,
            symbol: symbols[item.type] ?? ItemType.symbol(of: item.type)
        )
    }

    private func place(of item: ListedItem) -> String? {
        if let area = item.area { return places[area] ?? (isInGroups ? String(localized: .Items.unknownPlace) : nil) }
        return isPlaceKnown ? nil : String(localized: .Items.unassigned)
    }

    private func value(of item: ListedItem) -> String? {
        guard let worth = item.prices.worth(in: currency), worth > 0 else { return nil }
        return worth.money(in: currency)
    }
}

extension Decimal {
    /// An amount in the form of the language of the person. A whole one has no decimals.
    func money(in currency: String) -> String {
        var whole = Decimal()
        var amount = self
        NSDecimalRound(&whole, &amount, 0, .plain)
        let style = Decimal.FormatStyle.Currency(code: currency)
        return whole == self ? formatted(style.precision(.fractionLength(0))) : formatted(style)
    }
}

extension ItemStatus {
    var label: LocalizedStringResource {
        switch self {
        case .inUse: .Items.statusInUse
        case .sold: .Items.statusSold
        case .lost: .Items.statusLost
        case .disposed: .Items.statusDisposed
        case .writtenOff: .Items.statusWrittenOff
        case .donated: .Items.statusDonated
        case .stolen: .Items.statusStolen
        }
    }
}

extension WarrantyState {
    var label: LocalizedStringResource {
        switch self {
        case .active: .Items.warrantyActive
        case .expiring: .Items.warrantyExpiring
        case .expired: .Items.warrantyExpired
        }
    }
}

extension ItemGap {
    var label: LocalizedStringResource {
        switch self {
        case .photo: .Items.gapPhoto
        case .purchasePrice: .Items.gapPrice
        case .purchaseDate: .Items.gapDate
        case .tags: .Items.gapTags
        }
    }
}

extension ItemOrder {
    var label: LocalizedStringResource {
        switch self {
        case .name: .Items.sortName
        case .nameDescending: .Items.sortNameDesc
        case .newest: .Items.sortNewest
        case .oldest: .Items.sortOldest
        case .mostValuable: .Items.sortValue
        }
    }
}
