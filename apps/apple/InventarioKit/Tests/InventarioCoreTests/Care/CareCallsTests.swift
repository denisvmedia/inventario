import Foundation
import Testing

@testable import InventarioCore

/// What the app asks the server for the records of an item.
@Suite(.timeLimit(.minutes(5)))
struct CareCallsTests {
    private let home = Inventory.sample("home")

    private func day(_ text: String) throws -> Day { try #require(Day(text)) }

    private func record(_ kind: CareKind, _ row: JSONValue = [:]) throws -> CareRecord {
        var object = row.object
        object["id"] = "r1"
        return try CareRecord(kind, .object(object))
    }

    private func sent(to server: StubServer) throws -> JSONValue {
        try JSONValue(json: try #require(server.requests.last).body)["data"]
    }

    @Test(arguments: [
        (CareKind.loans, "commodities/i1/loans", "commodities/i1/loans/r1", "commodity_loans"),
        (.services, "commodities/i1/services", "commodities/i1/services/r1", "commodity_services"),
        (.reminders, "commodities/i1/reminders", "reminders/r1", "commodity_reminders"),
        (.maintenance, "commodities/i1/maintenance", "maintenance/r1", "maintenance_schedules"),
        (.supplies, "commodities/i1/supplies", "commodities/i1/supplies/r1", "commodity_supply_links")
    ])
    func eachKindHasItsPaths(kind: CareKind, list: String, record path: String, type: String) async throws {
        let server = try await StubServer()
        let connection = try Connection.sample(server)
        var fields = CareFields(kind, today: try day("2026-12-26"), currency: "EUR")
        fields.name = "Something"
        fields.link = "https://shop.example.org"
        let old = try record(kind)

        try await connection.add(fields, toItem: "i1", in: home)
        #expect(server.targets.last == "POST /api/v1/g/home/\(list)")
        #expect(try sent(to: server)["type"].text == type)

        try await connection.change(old, to: fields, ofItem: "i1", in: home)
        #expect(server.targets.last == "PATCH /api/v1/g/home/\(path)")
        #expect(try sent(to: server)["type"].text == type)

        try await connection.delete(old, ofItem: "i1", in: home)
        #expect(server.targets.last == "DELETE /api/v1/g/home/\(path)")
    }

    @Test(arguments: [
        (CareKind.loans, "commodities/i1/loans/r1/return", "returned_at"),
        (.services, "commodities/i1/services/r1/return", "returned_at"),
        (.maintenance, "maintenance/r1/done", "done_at")
    ])
    func aRecordEndsOnTheChosenDay(kind: CareKind, path: String, field: String) async throws {
        let server = try await StubServer()
        let finish = CareFinish(try record(kind), today: try day("2026-12-26"), currency: "EUR")

        try await Connection.sample(server).finish(finish, ofItem: "i1", in: home)

        #expect(server.targets == ["POST /api/v1/g/home/\(path)"])
        #expect(try sent(to: server)["attributes"] == .object([field: "2026-12-26"]))
    }

    @Test(arguments: [CareKind.reminders, .supplies])
    func theOtherKindsHaveNoEnd(kind: CareKind) async throws {
        let server = try await StubServer()
        let finish = CareFinish(try record(kind), today: try day("2026-12-26"), currency: "EUR")

        #expect(!kind.canFinish)
        await #expect(throws: Failure.unexpected) {
            try await Connection.sample(server).finish(finish, ofItem: "i1", in: home)
        }
        #expect(server.targets.isEmpty)
    }

    @Test
    func theCostOfARepairComesWithItsEnd() async throws {
        let server = try await StubServer()
        let service = try record(.services, ["provider_name": "Fixers", "cost_amount": "0", "cost_currency": ""])
        var finish = CareFinish(service, today: try day("2026-12-26"), currency: "EUR")
        #expect(finish.fields.cost.isEmpty)
        #expect(finish.fields.currency == "EUR")
        finish.fields.cost = "1 200,50"

        try await Connection.sample(server).finish(finish, ofItem: "i1", in: home)

        #expect(
            try sent(to: server)["attributes"]
                == ["returned_at": "2026-12-26", "cost_amount": "1200.50", "cost_currency": "EUR"]
        )
    }

    // MARK: - The records of an item

    @Test
    func theRecordsComeInTheOrderOfTheirKinds() async throws {
        let server = try await StubServer { request in
            // An item without records has `null` for them.
            guard let kind = CareKind.allCases.first(where: { request.target.hasSuffix("/\($0.rawValue)") }),
                kind != .services
            else { return .json(#"{"data": null}"#) }
            return .json(#"{"data": [{"id": "\#(kind.rawValue)", "due_back_at": "2026-12-31"}]}"#)
        }

        let records = try await Connection.sample(server).care(ofItem: "i1", in: home)

        #expect(records.map(\.kind) == [.loans, .reminders, .maintenance, .supplies])
        #expect(records.map(\.id) == ["loans", "reminders", "maintenance", "supplies"])
        #expect(records.first?.due == Day("2026-12-31"))
        let lists = CareKind.allCases.map { "GET /api/v1/g/home/commodities/i1/\($0.rawValue)" }
        #expect(Set(server.targets) == Set(lists))
    }

    @Test
    func aServerWithoutRemindersHasNone() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("/reminders") ? .status(404) : .json(#"{"data": []}"#)
        }

        #expect(try await Connection.sample(server).care(ofItem: "i1", in: home).isEmpty)
    }

    @Test(arguments: [CareKind.loans, .services, .maintenance, .supplies])
    func anotherMissingListIsAFailure(kind: CareKind) async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("/\(kind.rawValue)") ? .status(404) : .json(#"{"data": []}"#)
        }

        await #expect(throws: Failure.missing) {
            try await Connection.sample(server).care(ofItem: "i1", in: home)
        }
    }

    @Test
    func aFailureOfTheRemindersIsOneOfTheWholeAnswer() async throws {
        let server = try await StubServer { request in
            request.target.hasSuffix("/reminders") ? .status(500) : .json(#"{"data": []}"#)
        }

        await #expect(throws: Failure.self) { try await Connection.sample(server).care(ofItem: "i1", in: home) }
    }

    @Test
    func aFormWithoutAChangeSendsNothing() async throws {
        let server = try await StubServer()
        let old = try record(.loans, ["borrower_name": "Anna", "due_back_at": "2026-12-31"])

        try await Connection.sample(server).change(old, to: old.fields, ofItem: "i1", in: home)

        #expect(server.targets.isEmpty)
    }
}
