import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ItemCallsTests {
    private let home = Inventory.sample("home")

    @Test
    func aPageHasItemsWithTheirCovers() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [
                  {"id": "1", "attributes": {
                    "name": "Bicycle", "asset_number": 42, "status": "in_use", "type": "equipment",
                   "area_id": "a1", "current_price": "10.50", "warranty_expires_at": "2027-01-31"}},
                  {"id": "2", "attributes": {
                    "name": "Lamp", "asset_number": 12345, "status": "borrowed", "draft": true}}
                 ], "meta": {"commodities": 61, "total_pages": 3,
                  "covers": {"1": {"file_id": "f1", "thumbnails": {"small": "/small"}}}}}
                """
            )
        }

        let page = try await Connection.sample(server).items(of: home, CatalogQuery { $0.search = "a b" }, page: 2)

        #expect(
            server.targets == [
                "GET /api/v1/g/home/commodities?q=a%20b&include_inactive=false&page=2&per_page=30"
            ]
        )
        #expect(page.hasMore)
        #expect(page.total == 61)
        let (first, second) = (page.entries[0], page.entries[1])
        #expect(first.name == "Bicycle")
        #expect(first.assetID == "A-0042")
        #expect(first.area == "a1")
        #expect(first.prices.worth(in: "EUR") == 10.5)
        #expect(first.cover?.fileID == "f1")
        #expect(first.warranty(on: try #require(Day("2027-01-31"))) == .expiring)
        #expect(first.warranty(on: try #require(Day("2027-02-01"))) == .expired)
        #expect(second.assetID == "A-12345")
        #expect(second.status == nil)
        #expect(second.area == nil)
        #expect(second.isDraft)
        #expect(second.cover == nil)
    }

    @Test
    func theLastPageHasNoMore() async throws {
        let server = try await StubServer { _ in .json(#"{"data": [], "meta": {"commodities": 0, "total_pages": 1}}"#) }

        let page = try await Connection.sample(server).items(of: home, CatalogQuery(), size: 1)

        #expect(!page.hasMore)
        #expect(page.total == 0)
    }

    @Test
    func theActivityOfItemsComesFromTwoCounts() async throws {
        let server = try await StubServer { request in
            .json(request.target.contains("/loans/") ? #"{"data": {"1": 1, "2": 0}}"# : #"{"data": {"2": 2}}"#)
        }

        let activity = try await Connection.sample(server).activity(of: ["1", "2", "3"], in: home)

        #expect(
            activity == ["1": ItemActivity(isLent: true), "2": ItemActivity(isInService: true), "3": ItemActivity()]
        )
        #expect(
            Set(server.targets) == [
                "GET /api/v1/g/home/loans/counts?commodity_id=1&commodity_id=2&commodity_id=3",
                "GET /api/v1/g/home/services/counts?commodity_id=1&commodity_id=2&commodity_id=3"
            ]
        )
    }

    @Test
    func nothingIsAskedAboutNoItems() async throws {
        let server = try await StubServer { _ in .json("{}") }

        #expect(try await Connection.sample(server).activity(of: [], in: home).isEmpty)
        #expect(server.requests.isEmpty)
    }

    @Test(arguments: [
        "2027-02-29", "2026-13-01", "2026-00-10", "2026-1-1", "26-01-01", "2026-01-01T00:00:00Z", "+026-01-01"
    ])
    func aTextThatIsNoDayIsRefused(text: String) {
        #expect(Day(text) == nil)
    }

    @Test
    func daysAreCountedAcrossLeapYears() throws {
        #expect(try #require(Day("1970-01-01")).number == 0)
        #expect(try #require(Day("2000-03-01")).number == 11_017)
        #expect(try #require(Day("2028-02-28")) + 2 == Day("2028-03-01"))
        #expect(try #require(Day("2026-12-31")) + 1 == Day("2027-01-01"))
        #expect(Day.today(.init(timeIntervalSince1970: 86_399)).number == 0)
    }
}
