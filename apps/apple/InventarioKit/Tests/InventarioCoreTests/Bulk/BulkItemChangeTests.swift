import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct BulkItemChangeTests {
    private let home = Inventory.sample("home")

    private struct Example {
        let change: ItemChange
        let action: String
        var fields: JSONObject

        init(_ change: ItemChange, _ action: String, _ fields: JSONObject) {
            self.change = change
            self.action = action
            self.fields = fields
        }
    }

    @Test
    func bodies() async throws {
        let server = try await StubServer { _ in
            .json(#"{"data":{"attributes":{"succeeded":["b","a"]}}}"#)
        }
        let connection = try Connection.sample(server)
        var status = BulkStatus(today: try #require(Day("2026-03-26")))
        let inUse = status
        status.value = .lost
        status.note = "  Train  "
        let cases = [
            Example(.area(nil), "move", ["area_id": .null]),
            Example(.area("shelf"), "move", ["area_id": "shelf"]),
            Example(.inventory(.sample("club"), area: "desk"), "move-to-group", [
                "target_group": "club", "expected_currency": "EUR", "area_id": "desk"
            ]),
            Example(.inventory(.sample("club"), area: nil), "move-to-group", [
                "target_group": "club", "expected_currency": "EUR", "area_id": .null
            ]),
            Example(.type("bikes"), "update", ["patch": ["type": "bikes"]]),
            Example(.tags(add: ["Summer"], remove: ["winter"]), "update", [
                "patch": ["tags": ["add": ["Summer"], "remove": ["winter"]]]
            ]),
            Example(.status(inUse), "update", ["patch": ["status": ["value": "in_use"]]]),
            Example(.status(status), "update", [
                "patch": ["status": ["value": "lost", "date": "2026-03-26", "note": "Train"]]
            ]),
            Example(.trash, "delete", [:])
        ]
        for (index, entry) in cases.enumerated() {
            let result = await connection.apply(entry.change, to: ["b", "a"], in: home)
            #expect(result == ChangeResult(changed: ["b", "a"]))
            let request = try server.sent(index)
            #expect(request.method == "POST")
            #expect(request.target == "/api/v1/g/home/commodities/bulk-\(entry.action)")
            var expected = entry.fields
            expected["ids"] = ["b", "a"]
            let data = try JSONValue(json: request.body)["data"]
            #expect(data["type"] == "commodities")
            #expect(data["attributes"] == .object(expected))
        }
    }

    @Test
    func aSaleBelongsToOneItem() async throws {
        #expect(BulkStatus.choices == ItemStatus.allCases.filter { $0 != .sold })
        var status = BulkStatus(today: .today())
        status.note = String(repeating: "č", count: 1_001)
        #expect(status.note.count == 1_000)
        status.value = .sold
        let server = try await StubServer { _ in .status(400) }
        let result = try await Connection.sample(server).apply(.status(status), to: ["a"], in: home)
        #expect(result.failure != nil)
        #expect(server.requests.isEmpty)
    }

    @Test(arguments: [true, false])
    func batches(stop: Bool) async throws {
        let server = try await StubServer { request in
            let ids = (try? JSONValue(json: request.body))?["data"]["attributes"]["ids"].texts ?? []
            if ids.first == "100", stop { return .status(500) }
            let codes = ["0": "lent_out", "2": "unknown", "105": "in_trash", "200": "not_found"]
            let refused = ids.compactMap { id in
                codes[id].map { #"{"id":"\#(id)","name":"Bike \#(id)","code":"\#($0)"}"# }
            }
            let changed = ids.filter { codes[$0] == nil }.map { "\"\($0)\"" }
            return .json("""
                {"data":{"attributes":{"succeeded":[\(changed.joined(separator: ","))],
                    "failed":[\(refused.joined(separator: ","))]}}}
                """)
        }
        let ids = (0...200).map(String.init)
        let result = try await Connection.sample(server).apply(.trash, to: ids, in: home)
        let parts = try server.requests.map { try JSONValue(json: $0.body)["data"]["attributes"]["ids"].texts }
        #expect(parts.map(\.count) == (stop ? [100, 100] : [100, 100, 1]))
        #expect(parts.flatMap { $0 } == Array(ids.prefix(stop ? 200 : 201)))
        let refused: [ChangeResult.Refusal] = [
            .init(id: "0", name: "Bike 0", reason: .lent),
            .init(id: "2", name: "Bike 2", reason: .refused),
            .init(id: "105", name: "Bike 105", reason: .missing),
            .init(id: "200", name: "Bike 200", reason: .missing)
        ]
        #expect(result.refused == Array(refused.prefix(stop ? 2 : 4)))
        #expect(result.changed == ids.prefix(stop ? 100 : 201).filter { !refused.map(\.id).contains($0) })
        #expect(result.failure == (stop ? .server : nil))
    }
}
