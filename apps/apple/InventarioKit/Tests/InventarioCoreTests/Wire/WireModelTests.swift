import Foundation
import Testing

@testable import InventarioCore

struct WireModelTests {
    private func value(_ text: String) throws -> JSONValue { try JSONValue(json: Data(text.utf8)) }

    @Test
    func anInventoryIsReadWithEverythingTheAppsUse() throws {
        let inventory = try Inventory(value("""
            {"id": "1", "type": "groups", "attributes": {"slug": "home", "name": "Home", "icon": "🏠",
             "description": "Ours",
             "group_currency": "CZK", "current_user_role": "admin", "hidden_sections": ["loans"],
             "currency_migration_id": "m1"}}
            """))

        #expect(inventory.slug == "home")
        #expect(inventory.name == "Home")
        #expect(inventory.currency == "CZK")
        #expect(inventory.role == .admin)
        #expect(inventory.canWrite && inventory.canManagePlaces && !inventory.isOwner)
        #expect(inventory.hiddenSections == [.loans])
        #expect(inventory.isMigrating)
    }

    @Test
    func aValueThatThisVersionDoesNotKnowDoesNotFailTheRecord() throws {
        let inventory = try Inventory(value("""
            {"id": "1", "attributes": {"slug": "home", "current_user_role": "auditor",
             "hidden_sections": ["new", "loans"]}}
            """))
        #expect(inventory.role == nil)
        #expect(!inventory.canWrite && !inventory.canManagePlaces && !inventory.isOwner)
        #expect(inventory.hiddenSections == [.loans])
        #expect(!inventory.isMigrating)

        let file = try Attachment(value(#"{"id": "1", "attributes": {"category": "video", "links": null}}"#))
        #expect(file.kind == nil)
        #expect(file.links.isEmpty)
    }

    @Test
    func aRecordWithoutItsIdIsAMistake() throws {
        #expect(throws: Failure.unexpected) { try Inventory(value(#"{"attributes": {"slug": "home"}}"#)) }
        #expect(throws: Failure.unexpected) { try Account(value(#"{"name": "Person"}"#)) }
        #expect(throws: Failure.unexpected) { try ItemType(value(#"{"id": "1", "attributes": {}}"#)) }
    }

    // MARK: Changing an item

    /// Everything that the server sends for an item, with values that a typed model would change.
    private let record = """
        {"id":"i1","uuid":"u1","name":"Old","short_name":"Lamp","type":"tools","status":"sold","count":3,\
        "purchase_date":"2024-02-29","original_price":10.50,"original_price_currency":"EUR",\
        "converted_original_price":"262.5000000000000001","current_price":1e3,"sale_price":"20.00",\
        "status_date":"2025-01-01","status_note":"line\\nline \\u003cb\\u003e","warranty_expires_at":null,\
        "warranty_notes":"","seller_id":"s1","tags":["b","a","b"],"urls":"https://a.example\\nhttps://b.example",\
        "extra_serial_numbers":null,"part_numbers":[],"custom_fields":{"z":{"new":[1,{"b":2,"a":1.0}]},"a":null},\
        "draft":false,"cover_file_id":"f1","revision":7,"registered_date":"2024-01-01","deleted_at":null,"new_field":1}
        """

    @Test
    func aChangeSendsWhatItDoesNotEditByteForByte() throws {
        let current = try value(record).object
        var form = ItemFields()
        form.name = "New"

        let sent = form.edit(of: current)

        for name in ItemFields.writable {
            #expect(sent[name]?.json == current[name]?.json, "\(name)")
            let value = try #require(sent[name])
            let text = try #require(String(bytes: value.json, encoding: .utf8))
            #expect(record.contains("\"\(name)\":\(text)"), "\(name)")
        }
    }

    @Test
    func aChangeSendsNoFieldThatTheServerDoesNotTake() throws {
        var form = ItemFields()
        form.count = 1
        form.type = "books"
        form.purchase = ItemFields.Purchase()
        form.more = ItemFields.More()

        let sent = form.edit(of: try value(record).object)

        let edited = ["name", "brand", "model", "serial_number", "comments", "area_id"]
        #expect(Set(sent.names) == Set(ItemFields.writable + edited))
        #expect(ItemFields.writable.count == 22)
    }

    @Test
    func aDraftKeepsValuesThatTheAppDoesNotKnow() throws {
        let existing = try value(#"{"new_field":{"b":1.0,"a":[]},"custom_fields":{"x":{"deep":1.50}}}"#).object

        let sent = ItemFields().draft(type: "tools", existing: existing)

        #expect(sent["new_field"]?.json == Data(#"{"b":1.0,"a":[]}"#.utf8))
        #expect(sent["custom_fields"]?.json == Data(#"{"x":{"deep":1.50}}"#.utf8))
    }
}
