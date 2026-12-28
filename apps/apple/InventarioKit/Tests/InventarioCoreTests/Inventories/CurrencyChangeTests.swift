import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct CurrencyChangeTests {
    private let home = Inventory.sample("home")

    @Test
    func conversionUsesTheExactQuotedRateAndToken() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("/preview") {
                return .json("""
                    {"data":{"attributes":{"from_currency":"EUR","to_currency":"CZK","commodity_count":2,
                    "total_current_before":"10","total_current_after":"250.5","preview_token":"quote"}}}
                    """)
            }
            return .json(#"{"data":{}}"#)
        }
        let connection = try Connection.sample(server)
        let change = try #require(CurrencyChange(home, to: "czk", rate: "25,050"))
        let quote = try await connection.preview(change)
        #expect(quote.count == 2)
        #expect(quote.before == 10)
        #expect(quote.after == 250.5)
        try await connection.convert(quote)
        #expect(server.targets == [
            "POST /api/v1/g/home/currency-migrations/preview", "POST /api/v1/g/home/currency-migrations"
        ])
        let preview = try JSONValue(json: server.sent(0).body)
        let convert = try JSONValue(json: server.sent(1).body)
        #expect(preview["data"]["type"] == "currency-migrations")
        var fields = preview["data"]["attributes"].object
        #expect(fields["from_currency"] == "EUR")
        #expect(fields["to_currency"] == "CZK")
        #expect(fields["exchange_rate"]?.text == "25.050")
        #expect(fields["preview_token"] == nil)
        fields["preview_token"] = "quote"
        #expect(convert == ["data": ["type": "currency-migrations", "attributes": .object(fields)]])
    }

    @Test
    func onlyADifferentCurrencyAndAPositiveRateCanBeQuoted() {
        for code in ["eur", "EU", "C0D", "EURO"] { #expect(CurrencyChange(home, to: code, rate: "1") == nil) }
        for rate in ["0", "-1", "3,2.1", "1a", ""] { #expect(CurrencyChange(home, to: "USD", rate: rate) == nil) }
    }

    @Test
    func bothQueuedAndRunningChangesBlockTheForm() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"data":[{"id":"a","attributes":{"from_currency":"EUR","to_currency":"USD","status":"pending"}},
                {"id":"b","attributes":{"from_currency":"EUR","to_currency":"USD","status":"running"}},
                {"id":"c","attributes":{"from_currency":"EUR","to_currency":"USD","status":"completed"}}]}
                """)
        }
        let rows = try await Connection.sample(server).currencyHistory(in: home)
        #expect(rows.map(\.running) == [true, true, false])
    }
}
