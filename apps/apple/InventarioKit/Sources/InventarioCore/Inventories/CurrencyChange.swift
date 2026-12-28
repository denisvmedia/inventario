import Foundation

/// All the inputs of a preview, including its inventory. The rate travels as the exact JSON number.
public struct CurrencyChange: Sendable {
    let slug: String
    public let from: String
    public let target: String
    private let rate: JSONNumber

    public init?(_ inventory: Inventory, to code: String, rate: String) {
        let amount = rate.trimmed.replacingOccurrences(of: ",", with: ".")
        guard !inventory.isMigrating, let target = CurrencyCode(code), target.text != inventory.currency,
              amount.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              let number = JSONNumber(text: amount), let value = number.decimal, value > 0 else { return nil }
        slug = inventory.slug
        from = inventory.currency
        self.target = target.text
        self.rate = number
    }

    public var equation: String { "1 \(from) = \(rate.literal) \(target)" }

    func request(token: String? = nil) -> JSONValue {
        var fields: JSONObject = [
            "from_currency": .text(from), "to_currency": .text(target), "exchange_rate": .number(rate)
        ]
        if let token { fields["preview_token"] = .text(token) }
        return ["data": ["type": "currency-migrations", "attributes": .object(fields)]]
    }
}

public struct CurrencyPreview: Sendable, Confidential {
    public let change: CurrencyChange
    public let count: Int
    public let before: Decimal
    public let after: Decimal
    let token: String

    init(change: CurrencyChange, data: JSONValue) throws {
        guard data["from_currency"].text == change.from, data["to_currency"].text == change.target,
              let count = data["commodity_count"].int,
              let before = JSONNumber(text: data["total_current_before"].text)?.decimal,
              let after = JSONNumber(text: data["total_current_after"].text)?.decimal else { throw Failure.unexpected }
        self.change = change
        self.count = count
        self.before = before
        self.after = after
        token = try data.needed("preview_token")
    }
}

public struct CurrencyMigration: Identifiable, Sendable {
    public let id: String
    public let from: String
    public let target: String
    public let status: String
    public let date: Date?

    public var running: Bool { status == "pending" || status == "running" }

    init(_ row: JSONValue) throws {
        id = try row.needed("id")
        let data = row["attributes"]
        from = try data.needed("from_currency")
        target = try data.needed("to_currency")
        status = try data.needed("status")
        date = data["created_at"].moment
    }
}

extension Connection {
    public func currencyHistory(in inventory: Inventory) async throws -> [CurrencyMigration] {
        try await api(CurrencyCalls.history, inventory.slug)["data"].list.map(CurrencyMigration.init)
    }

    public func preview(_ change: CurrencyChange) async throws -> CurrencyPreview {
        let result = try await api(CurrencyCalls.preview, change.slug, body: change.request())
        return try CurrencyPreview(change: change, data: result["data"]["attributes"])
    }

    /// The caller cannot supply a different rate, target currency or inventory after seeing the totals.
    public func convert(_ preview: CurrencyPreview) async throws {
        let change = preview.change
        _ = try await api(CurrencyCalls.convert, change.slug, body: change.request(token: preview.token))
    }
}
