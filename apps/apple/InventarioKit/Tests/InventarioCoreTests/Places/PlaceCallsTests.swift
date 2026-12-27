import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct PlaceCallsTests {
    private let home = Inventory.sample("home")

    private func record(_ server: StubServer) throws -> JSONValue {
        try JSONValue(json: try #require(server.requests.last).body)["data"]
    }

    // MARK: - Totals

    @Test
    func theTotalsCountTheItemsInUse() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": {"id": "global", "type": "values", "attributes": {
                  "global_total": "300.5",
                  "location_totals": [
                    {"id": "l1", "name": "House", "value": "300.5", "valued_count": 2, "unvalued_count": 1,
                     "draft_count": 4, "inactive_count": 5}],
                  "area_totals": [
                    {"id": "a1", "name": "Kitchen", "value": "300.5", "valued_count": 2, "unvalued_count": 0},
                    {"id": "a2", "name": "Cellar", "value": "0", "valued_count": 0, "unvalued_count": 1},
                    {"id": "a3", "name": "Attic", "value": "0", "valued_count": 0, "unvalued_count": 0,
                     "draft_count": 1, "inactive_count": 2}]}}}
                """
            )
        }

        let totals = try await Connection.sample(server).placeTotals(in: home)

        #expect(server.targets == ["GET /api/v1/g/home/commodities/values"])
        #expect(
            totals == [
                "l1": PlaceTotal(items: 3, value: Decimal(string: "300.5") ?? 0),
                "a1": PlaceTotal(items: 2, value: Decimal(string: "300.5") ?? 0),
                "a2": PlaceTotal(items: 1, value: 0)
            ]
        )
    }

    // MARK: - Changes

    /// The server clears each field that is missing in the record.
    @Test
    func aLocationIsSentAsAWhole() async throws {
        let server = try await StubServer { _ in .json("{}") }
        let connection = try Connection.sample(server)
        var entry = LocationEntry(
            Location(id: "l1", name: "House", icon: "🦄", description: "Old", address: "First line\nSecond line")
        )
        entry.name = " Cabin "

        try await connection.save(entry, as: "l1", in: home)

        #expect(server.targets == ["PUT /api/v1/g/home/locations/l1"])
        let record = try record(server)
        #expect(record["id"] == "l1")
        #expect(record["type"] == "locations")
        #expect(
            record["attributes"] == [
                "name": "Cabin", "description": "Old", "address": "First line\nSecond line", "icon": "🦄"
            ]
        )
    }

    @Test
    func anAreaIsSentAsAWhole() async throws {
        let server = try await StubServer { _ in .json("{}") }
        let connection = try Connection.sample(server)
        var entry = AreaEntry(Area(id: "a1", location: "l1", name: "Kitchen", icon: "🍳"))
        entry.location = "l2"

        try await connection.save(entry, as: "a1", in: home)

        #expect(server.targets == ["PUT /api/v1/g/home/areas/a1"])
        let record = try record(server)
        #expect(record["id"] == "a1")
        #expect(record["type"] == "areas")
        #expect(record["attributes"] == ["name": "Kitchen", "location_id": "l2", "icon": "🍳"])
    }

    /// The server refuses a new record with an id.
    @Test
    func aNewPlaceHasNoID() async throws {
        let server = try await StubServer { _ in .status(201, "{}") }
        let connection = try Connection.sample(server)
        var (location, area) = (LocationEntry(), AreaEntry(in: "l1"))
        (location.name, area.name) = ("House", "Kitchen")

        try await connection.save(location, as: nil, in: home)
        #expect(server.targets.last == "POST /api/v1/g/home/locations")
        #expect(try record(server)["id"].isNull)
        #expect(
            try record(server)["attributes"] == ["name": "House", "description": "", "address": "", "icon": ""]
        )

        try await connection.save(area, as: nil, in: home)
        #expect(server.targets.last == "POST /api/v1/g/home/areas")
        #expect(try record(server)["id"].isNull)
        #expect(try record(server)["attributes"] == ["name": "Kitchen", "location_id": "l1", "icon": ""])
    }

    /// `cascade` would delete the items.
    @Test(arguments: [(PlaceKind.area, "areas"), (.location, "locations")])
    func theItemsOfADeletedPlaceStay(kind: PlaceKind, path: String) async throws {
        let server = try await StubServer { _ in .status(204) }

        try await Connection.sample(server).delete(kind, "p1", in: home)

        #expect(server.targets == ["DELETE /api/v1/g/home/\(path)/p1?strategy=unlink"])
    }

    @Test
    func aPlaceThatIsGoneAlreadyIsDeleted() async throws {
        let gone = try await StubServer { _ in .status(404) }
        try await Connection.sample(gone).delete(.area, "a1", in: home)

        let refusing = try await StubServer { _ in .status(403) }
        await #expect(throws: Failure.forbidden) {
            try await Connection.sample(refusing).delete(.area, "a1", in: home)
        }
    }

    // MARK: - Files

    @Test(arguments: PlaceKind.allCases)
    func aPlaceHasItsFiles(kind: PlaceKind) async throws {
        let limit = PageSize.scrolled
        let server = try await StubServer { _ in .files(Reply.row("1"), Reply.row("2"), total: limit * 2) }
        let connection = try Connection.sample(server)

        let page = try await connection.files(of: kind, "p1", in: home, page: 1)

        #expect(
            server.targets == [
                "GET /api/v1/g/home/files?linked_entity_type=\(kind.rawValue)&linked_entity_id=p1&page=1&limit=\(limit)"
            ]
        )
        #expect(page.entries.map(\.id) == ["1", "2"])
        #expect(page.hasMore)
        #expect(try await !connection.files(of: kind, "p1", in: home, page: 2).hasMore)
    }

    /// An area and an item can have the same file, and an id says nothing about the kind.
    @Test
    func onlyTheLinksToThePlaceAreRemoved() async throws {
        let server = try await StubServer { request in
            // Somebody was faster with the first one.
            request.target.hasSuffix("/k1") ? .status(404) : .status(204)
        }
        func link(_ id: String, _ type: String, _ entity: String) -> JSONValue {
            ["id": .text(id), "entity_type": .text(type), "entity_id": .text(entity)]
        }
        let file = try Attachment([
            "id": "f1",
            "attributes": [
                "links": [
                    link("k1", "area", "a1"), link("k2", "location", "a1"), link("k3", "commodity", "a1"),
                    link("k4", "area", "a2"), link("k5", "area", "a1")
                ]
            ]
        ])

        try await Connection.sample(server).unlink(file, from: .area, "a1", in: home)

        #expect(
            server.targets == ["DELETE /api/v1/g/home/files/f1/links/k1", "DELETE /api/v1/g/home/files/f1/links/k5"]
        )
    }
}
