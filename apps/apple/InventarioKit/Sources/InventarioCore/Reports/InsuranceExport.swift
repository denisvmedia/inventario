import Foundation

/// The insurance inventory keeps the price texts exactly as they came from the server.
enum InsuranceCSV {
    static let columns = "asset_id,item,serial_number,area,quantity,current_price,group_currency,"
        + "purchase_price,purchase_currency"

    static func cell(_ text: String) -> String {
        let lead = text.first { !$0.isWhitespace }
        let prefix = lead.map { "=+-@".contains($0) } == true ? "'" : ""
        return "\"" + prefix + text.replacing("\"", with: "\"\"") + "\""
    }

    static func row(_ row: JSONValue, places: [String: String], currency: String) throws -> String {
        let item = try ListedItem(row, covers: .null)
        let data = row["attributes"]
        return [
            item.assetID, item.name, data[Item.Field.serial].text, places[item.area ?? ""] ?? "",
            String(data[Item.Field.count].int ?? 1), data[ItemPrices.Field.current].text, currency,
            data[ItemPrices.Field.purchase].text, data[ItemPrices.Field.currency].text
        ].map(cell).joined(separator: ",")
    }
}

/// A complete PDF would exceed the 100-page selection limit. The caller can ask for fewer items.
public struct ReportLimitExceeded: Error {}

extension Connection {
    public func insuranceCSV(in inventory: Inventory) async throws -> Data {
        let places = try await reportPlaces(in: inventory)
        var file = Data((InsuranceCSV.columns + "\n").utf8)
        try await readSelection(in: inventory) { row, _ in
            let line = try InsuranceCSV.row(row, places: places, currency: inventory.currency)
            file.append(contentsOf: (line + "\n").utf8)
        }
        return file
    }

    public func insuranceItems(in inventory: Inventory, location: String) async throws -> [Item] {
        var items: [Item] = []
        try await readSelection(in: inventory, location: location, limit: 100) { row, cover in
            items.append(try Item(["data": row, "meta": ["cover": cover]]))
        }
        return items
    }

    /// Read all pages of one selection. Older servers can omit the digest. A missing total or digest on just
    /// some pages, duplicate ids, and an early end are all signs that we cannot export this selection.
    private func readSelection(
        in inventory: Inventory, location: String = "", limit: Int? = nil,
        add: (JSONValue, JSONValue) throws -> Void
    ) async throws {
        var query = CatalogQuery()
        query.location = location
        var page = 1
        var total: Int?
        var digest = ""
        var seen: Set<String> = []
        while true {
            try Task.checkCancellation()
            let parameters = query.parameters.map { URLQueryItem(name: $0.name, value: $0.value) } + [
                URLQueryItem(name: "page", value: String(page)),
                URLQueryItem(name: "per_page", value: String(PageSize.scrolled))
            ]
            let answer = try await api(Items.list, inventory.slug, query: parameters)
            let meta = answer["meta"]
            let count = meta[ListedItem.MetaField.total].int
            let selection = meta[InventoryReport.Selection.digest].text
            if page == 1 {
                total = count
                digest = selection
            }
            guard count == total, selection == digest else { throw Failure.exportChanged }
            let pages = meta[ListedItem.MetaField.pages].int ?? 0
            // Never hand someone an incomplete inventory as a finished report.
            if let limit, pages > limit { throw ReportLimitExceeded() }
            let rows = try answer.rows()
            for row in rows {
                let id = row["id"].text
                guard !id.isBlank, seen.insert(id).inserted else { throw Failure.exportChanged }
                try add(row, meta[ListedItem.MetaField.covers][id])
            }
            guard page < pages else { break }
            guard !rows.isEmpty else { throw Failure.exportChanged }
            page += 1
        }
        if let total, total != seen.count { throw Failure.exportChanged }
    }
}

/// Keep missing amounts separate from actual zero prices.
public struct ReportSum: Sendable {
    public private(set) var amount: Decimal = 0
    public private(set) var missing = 0

    public init(_ amounts: [Decimal?]) {
        for value in amounts {
            if let value { amount += value } else { missing += 1 }
        }
    }
}
