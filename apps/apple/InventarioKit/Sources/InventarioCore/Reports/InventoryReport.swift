import Foundation

/// Counts include retired items by type. The values and places are for items in use only.
public struct InventoryReport: Sendable {
    public struct Place: Sendable, Identifiable {
        public let id: String
        public let name: String
        public let value: Decimal
    }

    public struct Bucket: Sendable, Identifiable {
        public let id: String
        public let count: Int
        public let type: ItemType?
    }

    public let value: Decimal
    public let valued: Int
    public let unknown: Int
    public let warranties: [WarrantyState: Int]
    public let locations: [Place]
    public let areas: [Place]
    public let types: [Bucket]
}

extension InventoryReport: WireModel {
    enum Count: String, CaseIterable {
        case types
        case warranties = "warranty_statuses"
    }

    enum Value: String, CaseIterable {
        case total = "global_total"
        case valued = "valued_count"
        case unknown = "unvalued_count"
    }

    enum PlaceName: String, CaseIterable { case name }
    enum Selection: String, CaseIterable { case digest = "selection_digest" }

    static let schemas = [
        WireSchema("jsonapi.CommodityCounts", Count.allCases), WireSchema("jsonapi.ValueAttrs", Value.allCases),
        WireSchema("jsonapi.NamedTotal", PlaceName.allCases), WireSchema("jsonapi.CommoditiesMeta", Selection.allCases)
    ]

    init(counts: JSONValue, values: JSONValue, names: [ItemType]) throws {
        let data = counts["data"]
        let amounts = values["data"]["attributes"]
        guard !data[Count.types].isNull, !amounts.isNull else { throw Failure.unexpected }
        valued = amounts[Value.valued].int ?? 0
        unknown = amounts[Value.unknown].int ?? 0
        value = JSONNumber(text: amounts[Value.total].text)?.decimal ?? 0
        warranties = Dictionary(uniqueKeysWithValues: WarrantyState.allCases.map {
            ($0, data[Count.warranties][$0.rawValue].int ?? 0)
        })
        let buckets = data[Count.types]
        types = buckets.object.names.compactMap { slug -> Bucket? in
            guard let count = buckets[slug].int, count > 0 else { return nil }
            return Bucket(id: slug, count: count, type: names.first { $0.slug == slug })
        }.sorted { $0.count > $1.count }
        func places(_ field: PlaceTotal.ListField) -> [Place] {
            amounts[field].list.compactMap { row -> Place? in
                let total = PlaceTotal(row)
                guard total.items > 0 else { return nil }
                return Place(id: row[PlaceTotal.Field.id].text, name: row[PlaceName.name].text, value: total.value)
            }.sorted { $0.value > $1.value }
        }
        locations = places(.locations)
        areas = places(.areas)
    }
}

extension Connection {
    public func report(in inventory: Inventory) async throws -> InventoryReport {
        async let counts = api(Reports.counts, inventory.slug)
        async let values = api(Places.totals, inventory.slug)
        async let names = itemTypes(of: inventory)
        return try await InventoryReport(counts: counts, values: values, names: names)
    }

    /// The CSV and the printable report include the location even in a one-location inventory.
    public func reportPlaces(in inventory: Inventory) async throws -> [Area.ID: String] {
        async let locations = locations(of: inventory)
        async let areas = areas(of: inventory)
        let (places, rooms) = try await (locations, areas)
        let addresses = Dictionary(places.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var names: [Area.ID: String] = [:]
        for area in rooms {
            names[area.id] = [addresses[area.location], area.name].compactMap { $0 }.joined(separator: " / ")
        }
        return names
    }
}
