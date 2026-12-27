import Foundation
import Testing

@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct DraftTests {
    @Test
    func aFormBecomesADraftWithItsFiles() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        user.type { $0.price = "cheap" }
        try user.add("picture")

        try await user.saveDraft()

        #expect(bench.requests() == ["POST drafts", "POST file", "POST links"])
        let values = try JSONValue(json: Data(bench.world.drafts[0].utf8))
        #expect(values["name"] == "Drill")
        #expect(values["original_price"] == "cheap")
        #expect(bench.world.files.map(\.links) == [["draft draft-1": "images"]])
        #expect(!user.form.isEdited)
    }

    /// The server gives back the draft of the first request with what it had then.
    @Test
    func aDraftWhoseAnswerGotLostGetsTheNewValues() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        bench.world.next("POST drafts", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.saveDraft() }

        user.type { $0.name = "Hammer" }
        try await user.saveDraft()

        #expect(bench.world.drafts.count == 1)
        #expect(bench.world.drafts[0].contains("Hammer"))
    }

    @Test
    func aChangeOfADraftWhoseAnswerGotLostIsNobodyElsesChange() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools", "count": "2"}"#)
        let user = try await FormUser.draft(id, at: bench)
        user.type { $0.name = "Hammer" }
        bench.world.next("PUT \(id)", .lostAnswer)
        await #expect(throws: Failure.network) { try await user.saveDraft() }

        try await user.saveDraft()

        #expect(bench.world.drafts.count == 1)
        #expect(bench.world.drafts[0].contains("Hammer"))
    }

    @Test
    func aDraftThatWasSavedBecomesTheItem() async throws {
        let bench = try await FormBench()
        let user = try await FormUser.new(at: bench)
        try user.add("picture")
        try await user.saveDraft()

        let id = try await user.save()

        #expect(bench.world.items == [id])
        #expect(bench.world.drafts.isEmpty)
        #expect(bench.world.files.map(\.links) == [["commodity \(id)": "images"]])
    }

    /// The person has changed it on the web, from the inbox.
    @Test
    func aChangeOfTheDraftElsewhereIsToldAndNothingIsLost() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools", "brand": "Acme", "comments": "Old"}"#)
        let user = try await FormUser.draft(id, at: bench)
        user.type {
            $0.name = "Hammer"
            $0.notes = "Mine"
        }
        bench.world.changeDraft(id, #"{"brand": "Northwind", "comments": "Theirs", "cover_file_id": "f1"}"#)

        await #expect(throws: FormRefusal.changed(both: [.notes])) { try await user.save() }

        #expect(bench.world.items.isEmpty)
        #expect(user.form.values.name == "Hammer")
        #expect(user.form.values.brand == "Northwind")
        #expect(user.form.values.notes == "Mine")
        #expect(user.form.isUnsaved)
        let item = try await user.save()
        #expect(try bench.item(item)["comments"] == "Mine")
        #expect(try bench.item(item)["brand"] == "Northwind")
    }

    @Test
    func aDraftThatSomebodyHasDeletedDoesNotTakeTheFormWithIt() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools"}"#)
        let user = try await FormUser.draft(id, at: bench)
        user.type { $0.name = "Hammer" }
        bench.world.deleteDrafts()

        let item = try await user.save()

        #expect(bench.world.items == [item])
        #expect(try bench.item(item)["name"] == "Hammer")
    }

    /// Two devices have the same draft open, and each saves it.
    @Test
    func aDraftThatIsAnItemAlreadyIsNoSecondItem() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools", "count": 1}"#)
        let one = try await FormUser.draft(id, at: bench)
        let other = try await FormUser.draft(id, at: bench, on: Folder())
        one.type { $0.brand = "Acme" }
        other.type { $0.name = "Hammer" }
        let item = try await one.save()

        await #expect(throws: FormRefusal.changed(both: [])) { try await other.save() }
        #expect(!other.form.isUnsaved)
        #expect(try await other.save() == item)

        #expect(bench.world.items == [item])
        #expect(try bench.item(item)["name"] == "Hammer")
        #expect(try bench.item(item)["brand"] == "Acme")
    }

    @Test
    func aDraftThatIsAnItemOpensAsThatItem() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools", "count": 1}"#)
        let item = try await FormUser.draft(id, at: bench).save()

        let form = try await bench.connection.form(for: .draft(id), in: bench.inventory)

        #expect(form.subject == .item(item))
        #expect(form.values.name == "Drill")
    }

    /// The server refuses an item with it, and nobody could find out why.
    @Test
    func aCoverThatIsNoPhotoOfTheDraftIsDropped() async throws {
        let bench = try await FormBench()
        let id = bench.world.putDraft(#"{"name": "Drill", "type": "tools", "cover_file_id": "gone"}"#)

        let user = try await FormUser.draft(id, at: bench)
        let item = try await user.save()

        #expect(bench.requests().contains("GET files"))
        #expect(try bench.item(item)["cover_file_id"] == nil)
    }

    // MARK: - A draft of the web form

    private static let fields = [
        CustomField.sample("number", .number), .sample("money", .money), .sample("note", .text),
        .sample("used", .boolean)
    ]
    private static let web = """
        {"name": "Drill", "type": "tools", "brand": "", "original_price": "1,234", "original_price_currency": "",
         "status": "", "count": "3", "purchase_date": "", "tags": ["home"], "future": {"kept": 1.50},
         "custom_fields": {
           "number": {"value": "1 200,5", "currency": ""}, "money": {"value": "about 5", "currency": "USD"},
           "note": {"value": "Rack B", "currency": ""}, "used": {"value": "false", "currency": ""},
           "unknown": {"value": "kept", "currency": ""}}}
        """

    @Test
    func aDraftOfTheWebKeepsEveryValue() async throws {
        let bench = try await FormBench(fields: Self.fields)
        let user = try await FormUser.draft(bench.world.putDraft(Self.web), at: bench)
        #expect(!user.form.isEdited)
        #expect(user.form.hasUnknownField(in: bench.context))
        #expect(user.form.values.currency == "EUR")
        #expect(user.form.values.quantity == "3")
        // An amount that can mean two is not taken for one of them.
        #expect(user.form.firstProblem(in: bench.context) == .custom("money"))
        #expect(user.form.problem(of: .price, in: bench.context) == .value(.amount))

        try await user.saveDraft()

        let values = try JSONValue(json: Data(bench.world.drafts[0].utf8))
        #expect(values["future"] == ["kept": 1.5])
        #expect(values["original_price"] == "1,234")
        #expect(
            values["custom_fields"] == [
                "number": "1200.5", "money": ["amount": "about 5", "currency": "USD"], "note": "Rack B",
                "used": false, "unknown": ["value": "kept", "currency": ""]
            ]
        )
    }
}

extension CustomField {
    static func sample(
        _ id: String, _ kind: CustomFieldKind, for types: [String: JSONValue] = [:], options: [String] = []
    ) -> CustomField {
        CustomField(
            id: id, name: id, kind: kind, options: options.map { Option(id: $0, label: $0) },
            templates: types.sorted { $0.key < $1.key }.map { Template(itemType: $0.key, defaultValue: $0.value) },
            itemCount: 0, trashedItemCount: 0, draftCount: 0
        )
    }
}

extension JSONValue: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .number(JSONNumber(literal: "\(value)")) }
}
