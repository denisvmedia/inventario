import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ItemFactTests {
    private let service = StubInventories()

    private func facts(_ fields: JSONObject, meta: JSONValue = [:]) async throws -> [ItemFact] {
        let workspace = try await Workspace.sample(service)
        await workspace.loadLists()
        return ItemFact.all(of: try .sample("1", fields, meta: meta), in: workspace)
    }

    private func field(_ id: String, _ kind: CustomFieldKind?, _ options: CustomField.Option...) -> CustomField {
        CustomField(
            id: id, name: "Field \(id)", kind: kind, options: options, templates: [], itemCount: 0,
            trashedItemCount: 0, draftCount: 0
        )
    }

    @Test
    func aBlankValueHasNoRow() async throws {
        #expect(try await facts(["count": 1, "serial_number": " ", "tags": [], "urls": ""]).isEmpty)
    }

    @Test
    func theRowsHaveTheirOrder() async throws {
        let shown = try await facts([
            "count": 12, "serial_number": "S1", "extra_serial_numbers": ["S2"], "part_numbers": ["P1", "P2"],
            "original_price": "100", "original_price_currency": "USD", "current_price": "80.50",
            "purchase_date": "2025-05-01", "tags": ["warm"], "urls": "https://shop.example/bicycles/"
        ])

        #expect(
            shown.map(\.id) == [
                "quantity_label", "serial_number", "part_numbers", "purchase_price", "current_value", "purchase_date",
                "web_tags", "link-0"
            ]
        )
        #expect(shown[0].value == "12")
        #expect(shown[1].value == "S1\nS2")
        #expect(shown[3].value == Decimal(100).money(in: "USD"))
        #expect(shown[4].value == Decimal(string: "80.5")?.money(in: "EUR"))
        #expect(shown[6].value == "warm")
        #expect(shown[7].value == "shop.example/bicycles")
        #expect(shown[7].copy == "https://shop.example/bicycles/")
    }

    /// The totals show an unknown price as nothing, and a price of zero is a price.
    @Test
    func aPriceOfZeroIsShown() async throws {
        let shown = try await facts(["original_price": "0", "original_price_currency": "EUR"])
        #expect(shown.map(\.id) == ["purchase_price"])
    }

    @Test
    func aCurrencyThatTheSystemDoesNotKnowKeepsItsCode() {
        #expect(Decimal(5).price(in: "QQQ") == "5 QQQ")
        #expect(Decimal(5).price(in: "EUR") == Decimal(5).money(in: "EUR"))
    }

    @Test
    func aCustomFieldIsShownByItsKind() async throws {
        let fields = [
            field("a", .boolean), field("b", .select, CustomField.Option(id: "o", label: "Green")), field("c", .money),
            field("d", .date), field("e", .itemLink), field("f", .itemLink), field("g", .url), field("h", nil),
            field("i", .text), field("j", .number)
        ]
        service.change { $0.customFields = .success(fields) }

        let shown = try await facts(
            [
                "custom_fields": [
                    "a": false, "b": "o", "c": ["amount": 50, "currency": "EUR"], "d": "2026-12-22", "e": "7", "f": "8",
                    "g": "https://example.org/a/", "h": "new", "i": .null, "j": 12
                ]
            ],
            meta: ["linked_items": ["7": ["name": "Pump", "trashed": false], "8": ["name": "Lamp", "trashed": true]]]
        )

        #expect(shown.map(\.id) == ["a", "b", "c", "d", "e", "f", "g", "h", "j"].map { "field-\($0)" })
        #expect(
            shown.map(\.value) == [
                "No", "Green", Decimal(50).money(in: "EUR"), Day("2026-12-22")?.shown, "Pump", "Lamp", "example.org/a",
                "new", "12"
            ]
        )
        #expect(shown[4].target == .item("7"))
        // An item in Trash has no page.
        #expect(shown[5].target == nil)
        #expect(shown[6].target == WebAddress("https://example.org/a/").map(ItemFact.Target.web))
    }

    @Test(arguments: [
        ("https://example.org/a/b/", "example.org/a/b"), ("HTTP://example.org", "example.org"),
        (" https://example.org/?q=1 ", "example.org/?q=1")
    ])
    func anAddressIsShownWithoutItsScheme(text: String, shown: String) {
        #expect(WebAddress(text)?.shown == shown)
    }

    @Test(arguments: [
        "example.org", "javascript:alert(1)", "file:///etc/hosts", "tel:123", "https://", "ftp://example.org", ""
    ])
    func anotherTextIsNoAddress(text: String) {
        #expect(WebAddress(text) == nil)
    }

    @Test
    func aFileIsNamedByItsKind() throws {
        #expect(try Attachment.sample("1", type: "application/pdf", title: "a").kindText == "PDF")
        #expect(try Attachment.sample("1", type: "application/zip", title: "a.tar.gz").kindText == "GZ")
        #expect(try Attachment.sample("1", type: "application/zip", title: "archive").kindText == "Document")
        #expect(try Attachment.sample("1", type: "text/plain", title: "a.txt").kindText == "Text")
    }
}
