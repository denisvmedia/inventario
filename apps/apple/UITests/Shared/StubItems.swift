import Foundation

/// The made-up items of an inventory of `StubInventario`, with the places, types, tags and sellers around them. The
/// answers follow the parameters that the item list sends.
enum StubItems {
    struct Item: Sendable {
        let id: Int
        var name: String
        var type = "equipment"
        var area: String?
        var status = "in_use"
        var value = 0
        var warranty = ""
        var tags: [String] = []
        var seller = ""
        var isLent = false
        var isInService = false
        var hasCover = true
    }

    /// As many as three pages of a list have.
    static let all: [Item] = named + (named.count + 1...80).map { number in
        Item(id: number, name: "Box \(number)", type: "other", area: areas[number % areas.count].id, hasCover: false)
    }

    private static let named: [Item] = [
        Item(id: 1, name: "Armchair", type: "furniture", area: "living", value: 5700, tags: ["home"], seller: "ikea"),
        Item(id: 2, name: "Bicycle", area: "cellar", value: 12500, isInService: true),
        Item(id: 3, name: "Camera with a wide lens and a bag for both of them", type: "electronics", area: "office",
             value: 27900, warranty: "2020-01-31", tags: ["work", "travel"]),
        Item(id: 4, name: "Coffee table", type: "furniture", area: "living", value: 4500, seller: "ikea"),
        Item(id: 5, name: "Desk lamp", type: "furniture", area: "office", value: 1200),
        Item(id: 6, name: "Drill", area: "cellar", value: 3400, isLent: true),
        Item(id: 7, name: "Fridge", type: "white_goods", area: "kitchen", value: 16400),
        Item(id: 8, name: "Guitar", type: "music", area: "living", value: 8900, tags: ["home"]),
        Item(id: 9, name: "Headphones", type: "electronics", value: 6200, tags: ["work"], isLent: true),
        Item(id: 10, name: "Laptop", type: "electronics", area: "office", value: 45000, tags: ["work"]),
        Item(id: 11, name: "Old phone", type: "electronics", area: "office", status: "sold", value: 900,
             tags: ["work"]),
        Item(id: 12, name: "Tent", area: "cottage", value: 7300, tags: ["travel"]),
        Item(id: 13, name: "Umbrella", type: "clothes", status: "lost")
    ]

    static let locations = [("flat", "Flat"), ("cabin", "Cabin")]
    static let areas = [
        (id: "living", location: "flat", name: "Living room"), (id: "kitchen", location: "flat", name: "Kitchen"),
        (id: "office", location: "flat", name: "Office"), (id: "cellar", location: "flat", name: "Cellar"),
        (id: "cottage", location: "cabin", name: "Attic")
    ]
    private static let types = [
        ("electronics", "Electronics", "laptop"), ("equipment", "Equipment", "wrench"),
        ("furniture", "Furniture", "armchair"), ("music", "Music", "guitar"), ("other", "Other", "package")
    ]
    private static let tags = [("home", "Home"), ("travel", "Travel"), ("work", "Work")]
    private static let views = [
        ("Work things", "tags=work&include_inactive=false", "null"),
        ("Of the old seller", "seller_id=gone", #"{"code": "missing"}"#)
    ]

    // MARK: - The answers

    /// Nil for a request that is not about items. `path` is the part after the inventory.
    static func answer(_ path: String, _ query: [URLQueryItem], of items: [Item] = all) -> String? {
        switch path {
        case "commodities": page(query, of: items)
        case "loans/counts": counts(query, of: items, \.isLent)
        case "services/counts": counts(query, of: items, \.isInService)
        case "locations": list(locations.map { row($0.0, ["name": $0.1]) }, total: "locations")
        case "areas": list(areas.map { row($0.id, ["name": $0.name, "location_id": $0.location]) }, total: "areas")
        case "item-types": list(types.map { row($0.0, ["slug": $0.0, "name": $0.1, "icon": $0.2]) })
        case "tags": list(tags.map { #"{"id": "\#($0.0)", "slug": "\#($0.0)", "label": "\#($0.1)"}"# }, total: "total")
        case "sellers": list([row("ikea", ["name": "Furniture shop"])])
        case "saved-views":
            list(views.enumerated().map { number, view in
                let attributes = #""name": "\#(view.0)", "query": "\#(view.1)", "query_error": \#(view.2)"#
                return "{\"id\": \"\(number)\", \"attributes\": {\(attributes)}}"
            })
        default: report(path)
        }
    }

    private static func report(_ path: String) -> String? {
        switch path {
        case "commodities/counts":
            """
            {"data":{"types":{"equipment":4,"furniture":3,"other":67,"electronics":4,"music":1,"white_goods":1},
                     "warranty_statuses":{"active":1,"expiring":0,"expired":1}}}
            """
        case "commodities/values":
            """
            {"data":{"attributes":{"global_total":"139000","valued_count":11,"unvalued_count":67,
             "location_totals":[{"id":"flat","name":"Flat","value":"125500","valued_count":9},
                                {"id":"cabin","name":"Cabin","value":"7300","valued_count":1}],
             "area_totals":[{"id":"kitchen","name":"Kitchen","value":"16400","valued_count":1}]}}}
            """
        default: nil
        }
    }

    private static func page(_ query: [URLQueryItem], of items: [Item]) -> String {
        let found = items.filter { item in query.allSatisfy { matches(item, $0, statuses(query)) } }
        let sorted = query.first { $0.name == "sort" }?.value == "-name" ? found.reversed() : found
        func number(_ name: String) -> Int { query.first { $0.name == name }?.value.flatMap(Int.init) ?? 1 }
        let (page, size) = (number("page"), number("per_page"))
        let rows = sorted.dropFirst((page - 1) * size).prefix(size)
        let covers = rows.filter(\.hasCover).map { item in
            let link = "/api/v1/files/download/thumbnails/\(item.id)/medium"
            return #""\#(item.id)": {"file_id": "\#(item.id)", "thumbnails": {"medium": "\#(link)"}}"#
        }
        return """
            {"data": [\(rows.map(json).joined(separator: ","))], "meta": {"commodities": \(found.count),
             "total_pages": \((found.count + size - 1) / size), "covers": {\(covers.joined(separator: ","))}}}
            """
    }

    private static func statuses(_ query: [URLQueryItem]) -> [String] {
        query.filter { $0.name == "status" }.compactMap(\.value)
    }

    private static func matches(_ item: Item, _ condition: URLQueryItem, _ statuses: [String]) -> Bool {
        let value = condition.value ?? ""
        let rules: [String: () -> Bool] = [
            "q": { item.name.localizedCaseInsensitiveContains(value) || assetID(item).contains(value) },
            "area_id": { item.area == value },
            "location_id": { areas.contains { $0.id == item.area && $0.location == value } },
            "unassigned": { item.area == nil },
            "type": { item.type == value },
            "status": { statuses.contains(item.status) },
            // The usual list has no archive, unless somebody asks for it.
            "include_inactive": { !statuses.isEmpty || item.status == "in_use" },
            // No item is under warranty.
            "warranty_status": { value == (item.warranty.isEmpty ? "none" : "expired") },
            "seller_id": { item.seller == value },
            "tags": { value.split(separator: ",").allSatisfy { item.tags.contains(String($0)) } },
            "lent_out": { item.isLent },
            "no_photo": { !item.hasCover },
            "no_tags": { item.tags.isEmpty }
        ]
        return rules[condition.name]?() ?? true
    }

    private static func assetID(_ item: Item) -> String { "A-" + String(format: "%04d", item.id) }

    private static func json(_ item: Item) -> String {
        row(String(item.id), [
            "name": item.name, "type": item.type, "status": item.status, "area_id": item.area ?? "",
            "current_price": item.value == 0 ? "" : String(item.value), "warranty_expires_at": item.warranty,
            "asset_number": item.id
        ])
    }

    private static func counts(
        _ query: [URLQueryItem], of items: [Item], _ isSet: KeyPath<Item, Bool>
    ) -> String {
        let ids = Set(query.compactMap(\.value))
        let counts = items.filter { ids.contains(String($0.id)) }.map { item in
            "\"\(item.id)\": \(item[keyPath: isSet] ? 1 : 0)"
        }
        return "{\"data\": {\(counts.joined(separator: ","))}}"
    }

    private static func row(_ id: String, _ attributes: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: ["id": id, "attributes": attributes])) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }

    private static func list(_ rows: [String], total: String = "total") -> String {
        "{\"data\": [\(rows.joined(separator: ","))], \"meta\": {\"\(total)\": \(rows.count)}}"
    }
}
