import Foundation
import Testing

@testable import InventarioCore

struct ReportTests {
    private let home = Inventory.sample("home")

    @Test
    func onlyPlacesInUseAndTypesWithItemsAppear() throws {
        let report = try InventoryReport(
            counts: ["data": ["types": ["car": 4, "bike": 0], "warranty_statuses": ["expiring": 2]]],
            values: ["data": ["attributes": [
                "location_totals": [
                    ["id": "l1", "name": "Office", "valued_count": 0, "unvalued_count": 1],
                    ["id": "l2", "name": "House", "inactive_count": 3]
                ],
                "valued_count": 0, "unvalued_count": 1
            ]]], names: []
        )
        #expect(report.valued == 0 && report.unknown == 1)
        #expect(report.warranties[.expiring] == 2)
        #expect(report.types.map(\.id) == ["car"])
        #expect(report.locations.map(\.name) == ["Office"])
    }

    @Test(arguments: ["digest", "total", "id", "short"])
    func anExportOnlyContainsOneSelection(change: String) async throws {
        let server = try await StubServer { request in
            guard request.target.contains("/commodities?") else { return .json(#"{"data":[]}"#) }
            let second = request.target.contains("page=2")
            let id = second && change != "id" ? "b" : "a"
            let digest = second && change == "digest" ? "new" : "first"
            let total = change == "short" || second && change == "total" ? 3 : 2
            return .json("""
                {"data":[{"id":"\(id)","attributes":{"name":"Bike"}}],
                 "meta":{"selection_digest":"\(digest)","commodities":\(total),"total_pages":2}}
                """)
        }
        let connection = try Connection.sample(server)
        await #expect(throws: Failure.exportChanged) { try await connection.insuranceCSV(in: home) }
        #expect(server.targets.filter { $0.contains("include_inactive=false") }.count == 2)
    }

    @Test
    func costsAndEstimatesOmitMissingPrices() {
        let prices = [
            ItemPrices(["original_price": "10", "original_price_currency": "eur", "converted_original_price": "0"]),
            ItemPrices(["current_price": "0", "original_price_currency": "USD", "converted_original_price": "12"]),
            ItemPrices(["original_price": "5", "original_price_currency": "USD"]),
            ItemPrices(["original_price_currency": "EUR", "converted_original_price": "0", "current_price": "4"])
        ]
        let costs = ReportSum(prices.map { $0.cost(in: home.currency) })
        let values = ReportSum(prices.map { $0.worth(in: home.currency) })
        #expect(costs.amount == 22 && costs.missing == 2)
        #expect(values.amount == 14 && values.missing == 1)
    }

    @Test
    func labelTextAndScannerAddresses() throws {
        let endpoint = try Endpoint("https://example.org:8443/prefix/api/v1/")
        let item = try Item(["data": ["id": "i", "attributes": [
            "asset_number": 54, "name": "Bike", "serial_number": "123"
        ]]])
        let area = Area(id: "a", location: "1", name: "Garage", icon: "")
        let bike = try PrintLabel(item: item, inventory: home, server: endpoint)
        let garage = try PrintLabel(area: area, location: "House", inventory: home, server: endpoint)
        #expect(bike.lines == ["A-0054", "Bike", "123"])
        #expect(garage.lines == ["Garage", "House", "home"])
        #expect(bike.address.absoluteString == "https://example.org:8443/prefix/g/home/commodities/i")
        #expect(garage.address.absoluteString == "https://example.org:8443/prefix/g/home/areas/a")
        #expect(endpoint.label(bike.address.absoluteString)?.target == .item("i"))
        #expect(endpoint.label(garage.address.absoluteString)?.target == .area("a"))
    }

    @Test(arguments: LabelSheet.allCases)
    func skippedPositionsOnlyAffectTheFirstSheet(sheet: LabelSheet) {
        let last = sheet.position(0, skipping: sheet.capacity - 1)
        let first = sheet.position(1, skipping: sheet.capacity - 1)
        #expect(last.page == 0 && first.page == 1)
        #expect(first.frame == sheet.position(0, skipping: 0).frame)
        #expect(abs(last.frame.maxX + first.frame.minX - sheet.page.width) < 0.01)
        #expect(abs(last.frame.maxY + first.frame.minY - sheet.page.height) < 0.01)
        if sheet != .single {
            #expect(sheet.position(0, skipping: 1).frame.minX > first.frame.maxX)
            #expect(sheet.position(0, skipping: 3).frame.minY == first.frame.maxY)
        }
    }
}
