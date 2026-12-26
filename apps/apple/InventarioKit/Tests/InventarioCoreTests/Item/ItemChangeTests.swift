import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ItemChangeTests {
    private let home = Inventory.sample("home")
    private let today = Day.today()

    /// The record of an item with a field that this version does not know.
    private static func record(revision: Int = 7, status: String = "in_use") -> String {
        """
        {"data": {"id": "1", "type": "commodities", "attributes": {
          "name": "Bicycle", "short_name": "Bike", "status": "\(status)", "count": 1, "revision": \(revision),
          "original_price": "100.50", "converted_original_price": "4.10", "seller_id": null, "tags": ["sport"],
          "custom_fields": {"f1": 10.50}, "cover_file_id": "p1",
          "color_of_the_future": {"shade": "teal", "depth": 1.0}}}}
        """
    }

    private func server(revision: Int = 7) async throws -> StubServer {
        try await StubServer { _ in .json(Self.record(revision: revision)) }
    }

    /// What the last request has sent as the record of the item.
    private func sent(to server: StubServer) throws -> JSONObject {
        let request = try #require(server.requests.last)
        #expect(request.method == "PUT")
        let data = try JSONValue(json: request.body)["data"]
        #expect(data["type"] == "commodities")
        #expect(data["id"] == "1")
        return data["attributes"].object
    }

    @Test
    func aNewStatusKeepsEveryOtherField() async throws {
        let server = try await server()
        let connection = try Connection.sample(server)
        let item = try await connection.item("1", in: home)
        var change = StatusChange(of: item, today: today)
        change.status = .sold
        change.date = try #require(Day("2026-12-20"))
        change.note = " To a neighbor "
        change.price = "1 200,50"

        try await connection.change(change, of: item, in: home)

        #expect(server.targets.last == "PUT /api/v1/g/home/commodities/1")
        var expected = try JSONValue(json: Data(Self.record().utf8))["data"]["attributes"].object
        expected["status"] = "sold"
        expected["status_date"] = "2026-12-20"
        expected["status_note"] = "To a neighbor"
        expected["sale_price"] = "1200.50"
        #expect(try sent(to: server) == expected)
    }

    @Test
    func anItemInUseAgainHasNoDateNoNoteAndNoPrice() async throws {
        let server = try await StubServer { _ in .json(Self.record(status: "sold")) }
        let connection = try Connection.sample(server)
        let item = try await connection.item("1", in: home)
        var change = StatusChange(of: item, today: today)
        change.note = "Old note"
        change.price = "5"
        change.status = .inUse

        try await connection.change(change, of: item, in: home)

        let record = try sent(to: server)
        #expect(record["status"] == "in_use")
        #expect(record["status_date"] == .null)
        #expect(record["status_note"] == "")
        #expect(record["sale_price"] == .null)
        #expect(record["revision"] == 7)
    }

    @Test
    func onlyASoldItemHasASalePrice() async throws {
        let server = try await server()
        let connection = try Connection.sample(server)
        let item = try await connection.item("1", in: home)
        var change = StatusChange(of: item, today: today)
        change.price = "5"
        change.status = .donated

        try await connection.change(change, of: item, in: home)

        let record = try sent(to: server)
        #expect(record["sale_price"] == .null)
        #expect(record["status_date"] == .text(today.text))
    }

    @Test
    func aChangedItemIsNotWritten() async throws {
        let server = try await server(revision: 8)
        let connection = try Connection.sample(server)
        let old = try Item(try JSONValue(json: Data(Self.record().utf8)))

        await #expect(throws: Failure.conflict) {
            try await connection.change(StatusChange(of: old, today: today), of: old, in: home)
        }

        #expect(server.targets == ["GET /api/v1/g/home/commodities/1"])
    }

    /// The server would clear every field that is missing.
    @Test(arguments: [#"{"data": {"id": "1"}}"#, "{}", #"{"data": {"id": "2", "attributes": {"name": "Other"}}}"#])
    func anAnswerWithoutTheRecordIsNotSentBack(answer: String) async throws {
        let server = try await StubServer { _ in .json(answer) }
        let item = try Item(["data": ["id": "1", "attributes": ["name": "Bicycle"]]])

        await #expect(throws: Failure.unexpected) {
            try await Connection.sample(server).change(StatusChange(of: item, today: today), of: item, in: home)
        }

        #expect(server.requests.map(\.method) == ["GET"])
    }

    @Test
    func theSheetStartsWithWhatTheItemHas() throws {
        let sold = try Item(["data": ["id": "1", "attributes": [
            "status": "sold", "status_date": "2026-01-05", "status_note": "A note", "sale_price": "12.50"
        ]]])
        let inUse = try Item(["data": ["id": "1", "attributes": ["status": "in_use"]]])

        let change = StatusChange(of: sold, today: today)
        #expect(change.status == .sold)
        #expect(change.date == Day("2026-01-05"))
        #expect(change.note == "A note")
        #expect(change.price == "12.5")
        #expect(StatusChange(of: inUse, today: today).date == today)
    }

    /// A newer server can have a status that this version cannot name, and must not lose it.
    @Test
    func anUnknownStatusStaysUntilThePersonChoosesAnother() throws {
        let item = try Item(["data": ["id": "1", "attributes": ["status": "pawned"]]])
        var change = StatusChange(of: item, today: today)
        let record: JSONObject = ["status": "pawned", "status_note": "A note"]
        #expect(change.status == nil)
        #expect(!change.hasDetails)
        #expect(change.applied(to: record) == record)
        change.status = .lost
        #expect(change.applied(to: record)["status"] == "lost")
    }

    @Test
    func aSaleNeedsAPriceThatIsAnAmount() throws {
        func problem(from status: String, to next: ItemStatus, price: String) throws -> StatusChange.Problem? {
            let item = try Item(["data": ["id": "1", "attributes": ["status": .text(status)]]])
            var change = StatusChange(of: item, today: today)
            change.status = next
            change.price = price
            return change.problem
        }

        #expect(try problem(from: "in_use", to: .sold, price: " ") == .missingPrice)
        // The server asks for the price only when the item was in use.
        #expect(try problem(from: "lost", to: .sold, price: "") == nil)
        #expect(try problem(from: "in_use", to: .sold, price: "0") == nil)
        #expect(try problem(from: "in_use", to: .sold, price: "-1") == .price)
        #expect(try problem(from: "in_use", to: .sold, price: "cheap") == .price)
        #expect(try problem(from: "in_use", to: .lost, price: "cheap") == nil)
    }

    @Test
    func aLongNoteIsCut() throws {
        let item = try Item(["data": ["id": "1", "attributes": ["status": "lost"]]])
        var change = StatusChange(of: item, today: today)
        change.note = String(repeating: "é", count: 2000)
        #expect(change.applied(to: [:])["status_note"]?.text.unicodeScalars.count == 1024)
    }

    @Test(arguments: [
        ("0", "0"), ("1200", "1200"), ("1 200,50", "1200.50"), ("1\u{00A0}200", "1200"), ("1\u{202F}200", "1200"),
        ("12 345 678,5", "12345678.5"), ("19.99", "19.99"), (" 19,99 ", "19.99"), ("1,234", "1.234"),
        (",5", "0.5"), ("5,", "5"), ("-0", "-0")
    ])
    func anAmountIsReadTheWayPeopleTypeIt(text: String, sent: String) {
        #expect(Amount(text)?.sent == sent)
    }

    @Test(arguments: ["", "10 20", "1200 000", "1  200", "-1", "abc", "1,234.56", "12 CZK", ",", "٣"])
    func anotherTextIsNoAmount(text: String) {
        #expect(Amount(text) == nil)
    }

    // MARK: - The other actions

    @Test
    func eachActionIsOneRequest() async throws {
        let server = try await StubServer { _ in .json("{}") }
        let connection = try Connection.sample(server)

        try await connection.markReviewed("1", in: home)
        try await connection.linkDocument(" https://papers.example/17 ", title: " Receipt ", to: "1", in: home)
        try await connection.removeDocument("d1", from: "1", in: home)
        try await connection.moveToTrash("1", in: home)

        #expect(
            server.targets == [
                "PATCH /api/v1/g/home/commodities/1/draft", "POST /api/v1/g/home/commodities/1/document-references",
                "DELETE /api/v1/g/home/commodities/1/document-references/d1", "DELETE /api/v1/g/home/commodities/1"
            ]
        )
        #expect(
            try JSONValue(json: server.requests[0].body)
                == ["data": ["type": "commodity_draft_mark", "attributes": ["draft": false]]]
        )
        #expect(
            try JSONValue(json: server.requests[1].body)["data"]["attributes"]
                == ["url": "https://papers.example/17", "title": "Receipt"]
        )
    }
}
