import Foundation
import Testing

@testable import InventarioCore

struct OrganizeTests {
    private let home = Inventory.sample("home")

    @Test
    func fileTagsAreReadInPagesWithUsage() async throws {
        let server = try await StubServer { request in
            let id = request.target.contains("page=1&") ? "first" : "second"
            return .json("""
                {"data":[{"id":"\(id)","slug":"\(id)","label":"A","meta":{"usage":{"files":7}}}],"meta":{"total":2}}
                """)
        }
        let tags = try await Connection.sample(server).tags(forFiles: true, in: home)
        #expect(tags.map(\.fileCount) == [7, 7])
        #expect(server.targets == [1, 2].map {
            "GET /api/v1/g/home/tags?kind=file&include=usage&page=\($0)&per_page=50"
        })
    }

    @Test
    func aTagKeepsItsKindOnEdit() async throws {
        let tag = try ItemTag(["id": "red", "slug": "red", "label": "Red"])
        let server = try await StubServer { _ in .json("{}") }
        let connection = try Connection.sample(server)
        try await connection.organize(.tag(nil, forFiles: true, label: " Red ", color: .muted), in: home)
        try await connection.organize(.tag(tag, forFiles: true, label: "New", color: .blue), in: home)
        try await connection.organize(.delete(tag), in: home)
        #expect(server.targets == [
            "POST /api/v1/g/home/tags", "PATCH /api/v1/g/home/tags/red", "DELETE /api/v1/g/home/tags/red?force=true"
        ])
        let first = try JSONValue(json: server.requests[0].body)
        let second = try JSONValue(json: server.requests[1].body)
        #expect(first["data"]["attributes"] == ["label": "Red", "color": "muted", "kind": "file", "slug": "red"])
        #expect(second["data"]["attributes"] == ["label": "New", "color": "blue"])
        #expect(second["data"]["id"] == "red")
    }

    @Test
    func aNewItemTagGetsTheCanonicalSlug() {
        let request = OrganizationChange.tag(nil, forFiles: false, label: "Žluťoučký Жёлтый 123", color: .green)
        #expect(request.body?["data"]["attributes"]["kind"] == "commodity")
        #expect(request.body?["data"]["attributes"]["slug"] == "žluťoučký-жёлтый-123")
        #expect(OrganizationChange.tagSlug("  Kuchyne\u{30c} / USB---📦 書類! ") == "kuchyně-usb-書類")
        #expect(OrganizationChange.tagSlug("\u{301}नमस्ते / \u{301}ΟΣ") == "नमस्ते-ος")
        #expect(OrganizationChange.tagSlug("📦") == "")
    }

    @Test
    func aSellerCanClearAllDetails() throws {
        let seller = try Seller(["id": "shop", "attributes": ["name": "Shop", "website": "https://example.org"]])
        let update = OrganizationChange.seller(seller, name: "Books", website: "", contact: "", note: "")
        let body = try #require(update.body)
        #expect(body["data"]["type"] == "sellers")
        #expect(body["data"]["attributes"] == ["name": "Books", "website": "", "contact": "", "note": ""])
    }

    @Test
    func aBuiltInTypeKeepsItsTranslatedNameUntilRenamed() throws {
        let type = try ItemType(["id": "one", "attributes": ["slug": "other", "draft_count": 1]])
        let target = try ItemType(["id": "two", "attributes": ["slug": "tools", "trashed_item_count": 1]])
        #expect(type.isUsed && target.isUsed)
        let nameOnly = OrganizationChange.type(type, shownAs: "Other", name: "Parts", icon: type.icon)
        #expect(nameOnly.body?["data"]["attributes"] == ["name": "Parts"])
        let icon = OrganizationChange.type(type, shownAs: "Other", name: "Other ", icon: "car")
        #expect(icon.body?["data"]["attributes"] == ["icon": "car"])
        let renamed = OrganizationChange.type(type, shownAs: "Other", name: "Cars", icon: "car")
        #expect(renamed.body?["data"]["attributes"] == ["icon": "car", "name": "Cars"])
        let move = OrganizationChange.delete(type, movingTo: target)
        #expect(move.query == [URLQueryItem(name: "reassign_to", value: "two")])
        #expect(OrganizationChange.delete(type).query.isEmpty)
    }

    @Test
    func aNewViewHasTheWholeQueryAndAnEditLeavesItAlone() throws {
        let add = OrganizationChange.view(nil, name: "Work", shared: false, query: "tags=work")
        #expect(add.body?["data"]["attributes"] == [
            "name": "Work", "shared": false, "query": "tags=work", "show_in_sidebar": true
        ])
        let view = try SavedView(["id": "one", "attributes": ["name": "Work", "query": "tags=work"]])
        let edit = OrganizationChange.view(view, name: "Office", shared: true, query: "")
        #expect(edit.body?["data"]["attributes"] == ["name": "Office", "shared": true])
    }

    @Test
    func renamingAndMovingAChoicePreservesItsValuesAndDefault() throws {
        let field = try CustomField(["id": "one", "attributes": [
            "type": "select", "options": [
                ["id": "a", "label": "Red", "item_count": 4], ["id": "b", "label": "Green"]
            ], "templates": [["item_type_id": "t", "default_value": "a"]]
        ]])
        var draft = FieldDefinition(field, currency: "CZK")
        draft.moveChoice("b", by: -1)
        draft.savedChoices[1].label = " Crimson "
        draft.choices = "Blue\nGold"
        #expect(draft.hasDistinctChoices)
        #expect(draft.losses.isEmpty)
        let change = OrganizationChange.field(draft, name: "Color")
        #expect(change.body?["data"]["attributes"] == [
            "name": "Color", "type": "select",
            "options": [["label": "Green", "id": "b"], ["label": "Crimson", "id": "a"],
                        ["label": "Blue"], ["label": "Gold"]],
            "templates": [["item_type_id": "t", "default_value": "a"]]
        ])
        draft.savedChoices.removeLast()
        draft.choices = "Red"
        #expect(draft.options.map(\.id) == ["b", nil])
        #expect(draft.losses.map(\.itemCount) == [4])
        draft.choices = " Green "
        #expect(!draft.hasDistinctChoices)
        draft.savedChoices[0].label = " "
        #expect(!draft.hasDistinctChoices)
    }

    @Test
    func removingAnOptionClearsItsDefaultAndCountsValuesBeforeDeletion() throws {
        let field = try CustomField(["id": "one", "attributes": [
            "type": "select", "item_count": 4, "trashed_item_count": 2, "draft_count": 1,
            "options": [["id": "a", "label": "Red", "item_count": 4], ["id": "b", "label": "Green"]],
            "templates": [["item_type_id": "t", "default_value": "a"]]
        ]])
        var draft = FieldDefinition(field, currency: "CZK")
        draft.kind = .number
        draft.savedChoices[0].label = "Blue"
        draft.choices = "New"
        #expect(draft.kind == .select)
        #expect(draft.options.map(\.id) == ["a", "b", nil])
        #expect(draft.losses.isEmpty)
        draft.savedChoices.removeFirst()
        draft.choices = ""
        #expect(draft.losses.map(\.itemCount) == [4])
        let change = OrganizationChange.field(draft, name: "Color")
        #expect(change.body?["data"]["attributes"] == [
            "name": "Color", "type": "select", "options": [["label": "Green", "id": "b"]],
            "templates": [["item_type_id": "t", "default_value": nil]]
        ])
        #expect(OrganizationChange.delete(field).query == [
            URLQueryItem(name: "delete_values", value: "true"), URLQueryItem(name: "expected_values", value: "7")
        ])
    }

    @Test(arguments: ["text", "long_text"])
    func aRenameKeepsEmptyTextDefaults(kind: String) throws {
        let value: JSONValue = kind == "text" ? "" : "   "
        let field = try CustomField(["id": "one", "attributes": [
            "type": .text(kind), "templates": [
                ["item_type_id": "a", "default_value": value], ["item_type_id": "b", "default_value": nil],
                ["item_type_id": "c", "default_value": "Clear me"]
            ]
        ]])
        var draft = FieldDefinition(field, currency: "CZK")
        draft["c"] = ""
        #expect(draft.attributes("Title")["templates"] == [
            ["item_type_id": "a", "default_value": value], ["item_type_id": "b", "default_value": nil],
            ["item_type_id": "c", "default_value": nil]
        ])
    }

    @Test
    func longTextKeepsItsSpacesUntilCleared() {
        var draft = FieldDefinition(nil, currency: "CZK")
        draft.kind = .longText
        draft.types = ["a"]
        draft["a"] = "   "
        #expect(draft.attributes("Title")["templates"] == [["item_type_id": "a", "default_value": "   "]])
        draft["a"] = ""
        #expect(draft.attributes("Title")["templates"] == [["item_type_id": "a", "default_value": nil]])
    }

    @Test
    func defaultsKeepCurrenciesAndTypes() throws {
        let field = try CustomField(["id": "one", "attributes": [
            "type": "money", "templates": [["item_type_id": "a", "default_value": ["amount": "5", "currency": "EUR"]]]
        ]])
        var money = FieldDefinition(field, currency: "CZK")
        money.types.insert("b")
        money["b"] = "2,50"
        #expect(money.attributes("Price")["templates"] == [
            ["item_type_id": "a", "default_value": ["amount": "5", "currency": "EUR"]],
            ["item_type_id": "b", "default_value": ["amount": "2.50", "currency": "CZK"]]
        ])
        var draft = FieldDefinition(nil, currency: "CZK")
        draft.types = ["a"]
        draft.kind = .boolean
        draft["a"] = "false"
        #expect(draft.attributes("Working")["templates"] == [["item_type_id": "a", "default_value": false]])
        draft.kind = .number
        #expect(draft["a"].isEmpty)
        draft["a"] = "1 2"
        #expect(draft.problem(for: "a") == .amount)
        draft.kind = .select
        #expect(!draft.allowsDefaults)
        draft.kind = .itemLink
        #expect(!draft.allowsDefaults)
    }
}
