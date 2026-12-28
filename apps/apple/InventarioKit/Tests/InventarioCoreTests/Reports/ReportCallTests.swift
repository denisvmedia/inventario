import Foundation
import Testing

@testable import InventarioCore

struct ReportCallTests {
    private let home = Inventory.sample("home")

    @Test
    func countsAndValuesUseTheNamesOfTheInventory() async throws {
        let server = try await StubServer { request in
            if request.target.hasSuffix("/counts") {
                return .json(#"{"data":{"types":{"bike":3},"warranty_statuses":{"expired":2}}}"#)
            }
            if request.target.hasSuffix("/values") {
                return .json(#"{"data":{"attributes":{"global_total":"30","valued_count":1,"unvalued_count":2}}}"#)
            }
            return .json(#"{"data":[{"id":"type","attributes":{"slug":"bike","name":"Bicycle"}}]}"#)
        }
        let report = try await Connection.sample(server).report(in: home)
        #expect(report.types.first?.type?.name == "Bicycle")
        #expect(report.warranties[.expired] == 2)
        #expect(report.value == 30 && report.valued == 1 && report.unknown == 2)
        #expect(server.targets.sorted() == [
            "GET /api/v1/g/home/commodities/counts", "GET /api/v1/g/home/commodities/values",
            "GET /api/v1/g/home/item-types"
        ])
    }

    @Test
    func theCSVIncludesEveryPageAndTheFullPlaceNameOnAnOlderServer() async throws {
        let server = try await StubServer { request in
            if request.target.contains("/areas") {
                return .json(#"{"data":[{"id":"a","attributes":{"location_id":"l","name":"Hall"}}]}"#)
            }
            if request.target.contains("/locations") {
                return .json(#"{"data":[{"id":"l","attributes":{"name":"Office"}}]}"#)
            }
            let name = request.target.contains("page=2") ? "Stool" : "Chair"
            return .json("""
                {"data":[{"id":"\(name)","attributes":{"name":"\(name)","area_id":"a","current_price":"12.50"}}],
                 "meta":{"total_pages":2,"commodities":2}}
                """)
        }
        let data = try await Connection.sample(server).insuranceCSV(in: home)
        let rows = try #require(String(bytes: data, encoding: .utf8)).split(separator: "\n")
        #expect(rows.count == 3)
        #expect(rows.first == Substring(InsuranceCSV.columns))
        #expect(rows.dropFirst().first == #""","Chair","","Office / Hall","1","12.50","EUR","","""#)
        #expect(rows.last == #""","Stool","","Office / Hall","1","12.50","EUR","","""#)
    }

    @Test
    func anOversizedReportCannotLookComplete() async throws {
        let server = try await StubServer { _ in
            .json(#"{"data":[{"id":"one"}],"meta":{"commodities":3001,"total_pages":101}}"#)
        }
        let connection = try Connection.sample(server)
        await #expect(throws: ReportLimitExceeded.self) { try await connection.insuranceItems(in: home, location: "") }
        #expect(server.targets.count == 1)
    }

    @Test
    func aLocationReportKeepsTheCoverAndAllSerialNumbers() async throws {
        let server = try await StubServer { _ in
            .json("""
                {"data":[{"id":"id","attributes":{"name":"Stool","serial_number":"one",
                    "extra_serial_numbers":["two"]}}],"meta":{"commodities":1,"total_pages":1,
                    "covers":{"id":{"file_id":"pic","thumbnails":{"medium":"/photo"}}}}}
                """)
        }
        let items = try await Connection.sample(server).insuranceItems(in: home, location: "cabin")
        #expect(items.first?.summary.cover?.fileID == "pic")
        #expect(items.first?.serials == ["one", "two"])
        let target = try #require(server.targets.first)
        #expect(target.contains("per_page=30") && target.contains("location_id=cabin"))
        #expect(target.contains("include_inactive=false"))
    }
}
