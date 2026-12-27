import Foundation

/// How many items in use are in a place, and what they are worth. An item of a location is one in its areas.
public struct PlaceTotal: Sendable, Hashable {
    /// Also those whose value nobody knows.
    public let items: Int
    /// In the currency of the inventory.
    public let value: Decimal

    public init(items: Int, value: Decimal) {
        self.items = items
        self.value = value
    }
}

extension PlaceTotal: WireModel {
    enum Field: String, CaseIterable {
        case id, value
        case valued = "valued_count"
        case unvalued = "unvalued_count"
    }

    enum ListField: String, CaseIterable {
        case locations = "location_totals"
        case areas = "area_totals"
    }

    static let schemas = [
        WireSchema("jsonapi.NamedTotal", Field.allCases), WireSchema("jsonapi.ValueAttrs", ListField.allCases)
    ]

    init(_ row: JSONValue) {
        items = (row[Field.valued].int ?? 0) + (row[Field.unvalued].int ?? 0)
        value = JSONNumber(text: row[Field.value].text)?.decimal ?? 0
    }

    /// The totals of all locations and areas by their ids. A place that only has items out of use is not among them.
    static func all(in answer: JSONValue) -> [String: PlaceTotal] {
        let attributes = answer["data"]["attributes"]
        var totals: [String: PlaceTotal] = [:]
        for row in ListField.allCases.flatMap({ attributes[$0].list }) {
            let total = PlaceTotal(row)
            if total.items > 0 { totals[row[Field.id].text] = total }
        }
        return totals
    }
}
