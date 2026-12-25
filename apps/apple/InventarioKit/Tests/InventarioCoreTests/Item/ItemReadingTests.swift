import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct ItemReadingTests {
    private let home = Inventory.sample("home")

    @Test
    func anItemHasEverythingThatIsRecordedAboutIt() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": {"id": "1", "type": "commodities", "attributes": {
                  "name": "Bicycle", "asset_number": 42, "status": "sold", "status_date": "2026-12-20",
                  "status_note": "To a neighbor", "sale_price": "120.50", "type": "equipment", "count": 2,
                  "revision": 7,
                  "brand": "Maker", "model": "M1", "serial_number": "S1", "extra_serial_numbers": ["S2", ""],
                  "part_numbers": null, "purchase_date": "2024-05-01", "seller_id": "shop", "tags": ["sport"],
                  "urls": "https://example.org/a\\n\\nhttps://example.org/b", "comments": "Two lines\\nof notes",
                  "warranty_notes": "In the drawer", "custom_fields": {"f1": "red", "f2": "9"}}},
                 "meta": {"cover": {"file_id": "p1", "thumbnails": {"large": "/large"}},
                  "linked_items": {"9": {"name": "Pump", "trashed": true}}}}
                """
            )
        }

        let item = try await Connection.sample(server).item("1", in: home)

        #expect(server.targets == ["GET /api/v1/g/home/commodities/1"])
        #expect(item.id == "1")
        #expect(item.name == "Bicycle")
        #expect(item.summary.assetID == "A-0042")
        #expect(item.summary.cover?.fileID == "p1")
        #expect(item.revision == 7)
        #expect(item.brand == "Maker")
        #expect(item.model == "M1")
        #expect(item.count == 2)
        #expect(item.statusDate == Day("2026-12-20"))
        #expect(item.statusNote == "To a neighbor")
        #expect(item.salePrice == 120.5)
        #expect(item.purchaseDate == Day("2024-05-01"))
        #expect(item.warrantyNotes == "In the drawer")
        #expect(item.serials == ["S1", "S2"])
        #expect(item.partNumbers.isEmpty)
        #expect(item.seller == "shop")
        #expect(item.tags == ["sport"])
        #expect(item.webLinks == ["https://example.org/a", "https://example.org/b"])
        #expect(item.customValues == ["f1": "red", "f2": "9"])
        #expect(item.linkedItems == ["9": Item.Linked(["name": "Pump", "trashed": true])])
        #expect(item.notes == "Two lines\nof notes")
    }

    @Test
    func anItemWithANameOnlyIsReadToo() async throws {
        let server = try await StubServer { _ in .json(#"{"data": {"id": "1", "attributes": {"name": "Box"}}}"#) }

        let item = try await Connection.sample(server).item("1", in: home)

        #expect(item.count == 1)
        #expect(item.revision == nil)
        #expect(item.summary.cover == nil)
        #expect(item.serials.isEmpty && item.webLinks.isEmpty && item.linkedItems.isEmpty)
    }

    @Test
    func theFilesOfAnItemComeInPages() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [{"id": "p1", "attributes": {"title": "Front", "mime_type": "image/jpeg"}}],
                 "meta": {"total": 61, "signed_urls": {"p1": {"url": "/p1", "thumbnails": {"small": "/s"}}}}}
                """
            )
        }
        let connection = try Connection.sample(server)

        let second = try await connection.files(ofItem: "1", in: home, page: 2)
        let third = try await connection.files(ofItem: "1", in: home, page: 3)

        #expect(
            server.targets.first
                == "GET /api/v1/g/home/files?linked_entity_type=commodity&linked_entity_id=1&page=2&limit=30"
        )
        #expect(second.entries.map(\.title) == ["Front"])
        #expect(second.entries.first?.preview != nil)
        #expect(second.hasMore)
        #expect(!third.hasMore)
    }

    @Test
    func aLinkedDocumentWithoutATitleGoesByItsHost() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [
                  {"id": "d1", "attributes": {"url": "https://papers.example/documents/1/", "title": "Receipt",
                   "source_name": "Papers"}},
                  {"id": "d2", "attributes": {"url": "https://papers.example/documents/2/", "title": " "}}],
                 "meta": {"linked_items": {}}}
                """
            )
        }

        let documents = try await Connection.sample(server).documents(ofItem: "1", in: home)

        #expect(server.targets == ["GET /api/v1/g/home/document-references?commodity_id=1"])
        #expect(documents.map(\.title) == ["Receipt", "papers.example"])
        #expect(documents.map(\.source) == ["Papers", ""])
        #expect(documents.first?.address == "https://papers.example/documents/1/")
    }

    @Test
    func theHistoryTellsWhoChangedWhat() async throws {
        let server = try await StubServer { _ in
            .json(
                """
                {"data": [
                  {"id": "3", "kind": "status_changed", "occurred_at": "2026-12-22T23:30:00.157106Z",
                   "before": {"status": "in_use"}, "after": {"status": "sold"},
                   "meta": {"actor": {"id": "u", "name": "Made-up Person", "email": "person@example.org"}}},
                  {"id": "2", "kind": "painted", "occurred_at": "2026-12-22T01:00:00Z", "note": "Blue",
                   "meta": {"actor": {"id": "u", "name": "", "email": "person@example.org"}}},
                  {"id": "1", "kind": "lent_out", "occurred_at": "later", "after": {"borrower_name": "A neighbor"}}],
                 "meta": {"events": 3, "total": 53}}
                """
            )
        }

        let page = try await Connection.sample(server).history(ofItem: "1", in: home, page: 1)

        #expect(server.targets == ["GET /api/v1/g/home/commodities/1/events?page=1&per_page=50"])
        #expect(page.hasMore)
        let (first, second, third) = (page.entries[0], page.entries[1], page.entries[2])
        #expect(first.kind == .statusChanged)
        #expect(first.before?.status == .inUse)
        #expect(first.after?.status == .sold)
        #expect(first.actor == "Made-up Person")
        #expect(first.moment == Date(timeIntervalSince1970: 1_797_982_200))
        #expect(second.kind == nil)
        #expect(second.before == nil)
        #expect(second.note == "Blue")
        #expect(second.actor == "person@example.org")
        #expect(third.moment == nil)
        #expect(third.after?.borrower == "A neighbor")
        #expect(third.actor.isEmpty)
    }

    @Test
    func aDayGoesToTheServerAsItCame() throws {
        for text in ["1970-01-01", "2028-02-29", "2026-12-31", "1969-12-31"] {
            #expect(try #require(Day(text)).text == text)
        }
        #expect(Day("next week", in: .gmt) == nil)
        #expect(Day("", in: .gmt) == nil)
    }
}
