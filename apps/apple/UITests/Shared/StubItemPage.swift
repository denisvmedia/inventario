import Foundation

/// The answers about one of the items of `StubItems`: what is recorded about it, its files, its linked documents and
/// its history. "Bicycle" has something of everything, "Fridge" needs a review, and "Old phone" is sold.
enum StubItemPage {
    /// The photos of the bicycle, its cover first. The numbers choose the pictures in `StubCovers`.
    private static let photos = [
        (id: 2, title: "Bicycle"), (id: 14, title: "Frame number"), (id: 27, title: "Front lamp"),
        (id: 40, title: "Saddle"), (id: 53, title: "Receipt of the shop, photographed")
    ]

    /// Nil for a request that is not about one item. `path` is the part after the inventory.
    static func answer(_ path: String, _ query: [URLQueryItem]) -> String? {
        let parts = path.split(separator: "/")
        if parts.first == "commodities", parts.count > 1, let item = item(parts[1]) {
            return parts.count == 2 ? details(of: item) : parts[2] == "events" ? history : nil
        }
        func owner(_ name: String) -> StubItems.Item? {
            query.first { $0.name == name }?.value.flatMap { item($0) }
        }
        return switch path {
        case "files": owner("linked_entity_id").map(files)
        case "document-references": owner("commodity_id").map(documents)
        case "custom-fields": customFields
        default: nil
        }
    }

    private static func item(_ id: some StringProtocol) -> StubItems.Item? {
        StubItems.all.first { String($0.id) == id }
    }

    private static func details(of item: StubItems.Item) -> String {
        var attributes: [String: Any] = [
            "name": item.name, "type": item.type, "status": item.status, "area_id": item.area ?? "",
            "current_price": item.value == 0 ? "" : String(item.value), "warranty_expires_at": item.warranty,
            "asset_number": item.id, "tags": item.tags, "seller_id": item.seller, "count": 1, "revision": 1
        ]
        switch item.name {
        case "Bicycle":
            attributes.merge(
                [
                    "brand": "Northwind", "model": "City 28", "count": 2, "serial_number": "NW-28-0042",
                    "extra_serial_numbers": ["NW-28-0043"], "part_numbers": ["P-100", "P-200"],
                    "original_price": "14990.50", "original_price_currency": "CZK", "purchase_date": "2025-05-01",
                    "warranty_expires_at": "2040-05-01", "warranty_notes": "The card is in the drawer of the desk.",
                    "seller_id": "ikea", "tags": ["home", "travel"],
                    "comments": "Service it every spring.\nThe key of the lock hangs behind the door.",
                    "urls": "https://shop.example/bicycles/city-28/\nhttps://manuals.example/city-28.pdf",
                    "custom_fields": ["color": "green", "insured": true, "helmet": "1", "deposit": deposit]
                ] as [String: Any]
            ) { $1 }
        case "Old phone":
            attributes.merge(
                [
                    "original_price": "900", "original_price_currency": "USD", "sale_price": "120",
                    "status_date": "2026-11-20", "status_note": "Sold to a colleague."
                ] as [String: Any]
            ) { $1 }
        case "Fridge": attributes["draft"] = true
        default: break
        }
        let data = json(["id": String(item.id), "type": "commodities", "attributes": attributes])
        let id = item.id
        let cover = item.hasCover ? #""cover": {"file_id": "\#(id)", "thumbnails": \#(thumbnails(id))}, "# : ""
        return """
            {"data": \(data), "meta": {\(cover)"linked_items": {"1": {"name": "Armchair", "trashed": false}}}}
            """
    }

    private static let deposit: [String: any Sendable] = ["amount": 50, "currency": "EUR"]

    /// `more` are files that somebody has attached in the meantime. An item that a test has added has no others.
    static func files(of id: String, more: [String]) -> String { files(of: item(id), more: more) }

    private static func files(of item: StubItems.Item) -> String { files(of: item, more: []) }

    private static func files(of item: StubItems.Item?, more: [String]) -> String {
        let hasCover = item?.hasCover == true
        let photos = item?.name == "Bicycle" ? photos : hasCover ? [(id: item?.id ?? 0, title: item?.name ?? "")] : []
        var rows = photos.map { file("\($0.id)", $0.title, "image/jpeg", "images") }
        var linked = photos.map(\.id)
        if item?.name == "Bicycle" {
            let manual = "Manual of the bicycle with everything about its gears"
            // The scan is an image and no photo of the bicycle.
            rows.append(file("66", "Warranty card, scanned", "image/jpeg", "documents"))
            linked.append(66)
            rows.append(file("901", manual, "application/pdf", "documents"))
            rows.append(file("902", "Insurance.docx", "application/msword", "documents"))
        }
        rows += more
        let links = linked.map { id in
            #""\#(id)": {"url": "/api/v1/files/download/files/\#(id)", "thumbnails": \#(thumbnails(id))}"#
        }
        return """
            {"data": [\(rows.joined(separator: ","))],
             "meta": {"files": \(rows.count), "total": \(rows.count), "signed_urls": {\(links.joined(separator: ","))}}}
            """
    }

    private static func thumbnails(_ file: Int) -> String {
        #"{"medium": "/api/v1/files/download/thumbnails/\#(file)/medium"}"#
    }

    private static func file(_ id: String, _ title: String, _ type: String, _ category: String) -> String {
        json([
            "id": id, "attributes": ["title": title, "mime_type": type, "category": category, "size_bytes": 482_133]
        ])
    }

    private static func documents(of item: StubItems.Item) -> String {
        guard item.name == "Bicycle" else { return #"{"data": [], "meta": {"linked_items": {}}}"# }
        let rows = [
            json([
                "id": "d1", "type": "document_references",
                "attributes": [
                    "url": "https://papers.example/documents/17/", "title": "Receipt of the bicycle",
                    "source_name": "Papers"
                ]
            ]),
            json([
                "id": "d2", "type": "document_references",
                "attributes": ["url": "https://insurance.example/contract", "title": ""]
            ])
        ]
        return "{\"data\": [\(rows.joined(separator: ","))], \"meta\": {\"linked_items\": {}}}"
    }

    private static let customFields = """
        {"data": [
          {"id": "color", "attributes": {"name": "Color", "type": "select",
           "options": [{"id": "green", "label": "Dark green"}]}},
          {"id": "insured", "attributes": {"name": "Insured", "type": "boolean"}},
          {"id": "helmet", "attributes": {"name": "Goes with", "type": "item_link"}},
          {"id": "deposit", "attributes": {"name": "Deposit", "type": "money"}}
        ], "meta": {}}
        """

    private static let history: String = {
        let rows = [
            event("status_changed", "2026-12-20", ["status": "lost"], ["status": "in_use"]),
            event("price_changed", "2026-11-02", ["current_price": "13000"], ["current_price": "12500"]),
            event("moved", "2026-08-14", ["area_id": "cottage"], ["area_id": "cellar"]),
            event("lent_out", "2026-07-01", [:], ["borrower_name": "A neighbor"]),
            event("created", "2025-05-01", [:], ["name": "Bicycle"])
        ]
        return """
            {"data": [\(rows.joined(separator: ","))], "meta": {"events": \(rows.count), "total": \(rows.count)}}
            """
    }()

    private static func event(
        _ kind: String, _ day: String, _ before: [String: Any], _ after: [String: Any]
    ) -> String {
        json([
            "id": "\(kind)-\(day)", "type": "commodity_events", "kind": kind, "before": before, "after": after,
            "occurred_at": "\(day)T09:30:00.123456Z", "meta": ["actor": ["id": "user", "name": "Made-up Person"]]
        ])
    }

    private static func json(_ value: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value)) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }
}
