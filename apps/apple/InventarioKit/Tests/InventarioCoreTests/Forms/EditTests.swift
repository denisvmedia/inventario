import Foundation
import Testing

@testable import InventarioCore

/// A change of an item writes what the person has changed, and nothing else gets lost.
@Suite(.timeLimit(.minutes(5)))
struct EditTests {
    private static let record = """
        {"name": "Bicycle", "short_name": "Bicycle", "type": "other", "status": "sold", "status_date": "2026-01-05",
         "status_note": "To a neighbor", "sale_price": "90.00", "count": 1, "original_price": "100.50",
         "original_price_currency": "CZK", "converted_original_price": "4.10", "current_price": "", "tags": ["sport"],
         "seller_id": "s1", "custom_fields": {"length": 10.50, "size": "L"}, "cover_file_id": "p1", "draft": false,
         "urls": "https://a.example\\nhttps://b.example", "color_of_the_future": {"shade": "teal"}}
        """
    private static let fields = [CustomField.sample("length", .number), .sample("size", .text)]

    private func bench(_ record: String = record) async throws -> FormBench {
        let bench = try await FormBench(fields: Self.fields)
        bench.world.putItem("1", record)
        return bench
    }

    @Test
    func whatTheFormDoesNotShowComesBackUnchanged() async throws {
        let bench = try await bench()
        let before = try bench.item("1")
        let user = try await FormUser.item("1", at: bench)
        #expect(!user.form.isEdited)
        #expect(user.form.firstProblem(in: bench.context) == nil)
        user.type { $0.name = "Bike" }
        #expect(user.form.isEdited)

        #expect(try await user.save() == "1")

        let after = try bench.item("1")
        let changed = Set(before.names).union(after.names).filter { before[$0] != after[$0] }
        // The short name was made from the name, and the server takes a number as a text and the links as a list.
        #expect(changed == ["name", "short_name", "revision", "custom_fields", "urls", "current_price",
            "brand", "model", "serial_number", "comments", "area_id", "purchase_date", "warranty_expires_at",
            "warranty_notes", "extra_serial_numbers", "part_numbers"])
        #expect(after["short_name"] == "Bike")
        #expect(after["custom_fields"] == ["length": "10.5", "size": "L"])
        #expect(after["converted_original_price"] == "4.10")
        #expect(after["urls"] == ["https://a.example", "https://b.example"])
        #expect(!user.form.isEdited)
    }

    @Test
    func aClearedPriceIsGoneWithItsConversion() async throws {
        let bench = try await bench()
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.price = "" }

        try await user.save()

        #expect(try bench.item("1")["original_price"] == .null)
        #expect(try bench.item("1")["converted_original_price"] == .null)
    }

    @Test
    func aClearedCustomFieldIsSentAsNull() async throws {
        let bench = try await bench()
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.type("", into: Self.fields[0], usual: "EUR") }
        // It stays in the form, although it has no value any more.
        #expect(user.form.fields(in: bench.context).map(\.id) == ["length", "size"])

        try await user.save()

        let sent = try JSONValue(json: try #require(bench.server.requests.last).body)["data"]["attributes"]
        #expect(sent["custom_fields"].object["length"] == .null)
        #expect(try bench.item("1")["custom_fields"] == ["size": "L"])
    }

    // MARK: - Somebody else

    @Test
    func aChangeElsewhereIsToldAndNothingTypedIsLost() async throws {
        let bench = try await bench()
        let user = try await FormUser.item("1", at: bench)
        user.type {
            $0.name = "Bike"
            $0.notes = "Mine"
            $0.type("12", into: Self.fields[0], usual: "EUR")
        }
        bench.world.putItem("1", #"{"brand": "Northwind", "comments": "Theirs", "status": "lost"}"#)

        await #expect(throws: FormRefusal.changed(both: [.notes])) { try await user.save() }

        #expect(bench.requests().last == "GET 1", "Nothing is written")
        #expect(user.form.values.name == "Bike")
        #expect(user.form.values.brand == "Northwind")
        #expect(user.form.isEdited)
        try await user.save()
        let item = try bench.item("1")
        #expect(item["name"] == "Bike")
        #expect(item["brand"] == "Northwind")
        #expect(item["comments"] == "Mine")
        #expect(item["status"] == "lost")
        #expect(item["custom_fields"] == ["length": "12", "size": "L"])
    }

    /// The change was this one, and only the answer is missing.
    @Test
    func aLostAnswerIsNobodyElsesChange() async throws {
        let bench = try await bench()
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.price = "120,5" }
        bench.world.next("PUT 1", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.save() }

        try await user.restarted().save()

        #expect(bench.requests().filter { $0 == "PUT 1" }.count == 1)
        #expect(try bench.item("1")["original_price"] == "120.5")
    }

    @Test
    func anItemThatIsGoneKeepsTheForm() async throws {
        let bench = try await bench()
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.name = "Bike" }
        bench.world.deleteItems()
        bench.world.next("GET 1", .refusal(404))

        await #expect(throws: Failure.missing) { try await user.save() }

        #expect(user.form.values.name == "Bike")
    }

    // MARK: - Several pieces

    private static let withWarranty = """
        {"name": "Chair", "short_name": "Chair", "type": "other", "count": 1, "warranty_expires_at": "2030-01-31",
         "warranty_notes": "In the drawer", "original_price_currency": "EUR"}
        """

    /// The server refuses a new number together with the end of the warranty.
    @Test
    func severalPiecesLoseTheirWarrantyFirst() async throws {
        let bench = try await bench(Self.withWarranty)
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.quantity = "4" }

        try await user.save()

        #expect(try bench.item("1")["count"] == 4)
        #expect(try bench.item("1")["warranty_expires_at"] == .null)
        #expect(try bench.item("1")["warranty_notes"] == "")
    }

    @Test
    func anItemThatIsLentOutKeepsItsWarrantyAndItsNumber() async throws {
        let bench = try await bench(Self.withWarranty)
        bench.world.lend("1")
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.quantity = "4" }

        await #expect(throws: FormRefusal.oneUnit) { try await user.save() }

        #expect(try bench.item("1")["count"] == 1)
        #expect(try bench.item("1")["warranty_expires_at"] == "2030-01-31")
        #expect(!bench.requests().contains("PUT 1"))
        user.type { $0.quantity = "1" }
        #expect(user.form.values.warranty == "2030-01-31")
    }

    @Test
    func theWarrantyComesBackWithASinglePiece() async throws {
        let bench = try await bench(Self.withWarranty)
        let user = try await FormUser.item("1", at: bench)
        user.type { $0.quantity = "4" }
        let count = bench.server.requests.count
        // The warranty is gone, and then the server is.
        bench.world.next("PUT 1", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.save() }
        #expect(bench.server.requests.count > count)

        user.type { $0.quantity = "1" }
        // The lost answer looks like the change of somebody else, who has taken the warranty away.
        await #expect(throws: FormRefusal.changed(both: [])) { try await user.save() }
        #expect(user.form.values.warranty == "2030-01-31")
        try await user.save()
        #expect(try bench.item("1")["warranty_expires_at"] == "2030-01-31")
        #expect(try bench.item("1")["count"] == 1)
    }
}
