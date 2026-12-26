import Foundation
import Testing

@testable import InventarioCore

struct ItemFormTests {
    private static let types = [
        ItemType(id: "t1", slug: "tools", name: "Tools", icon: ""),
        ItemType(id: "t2", slug: "other", name: "Other", icon: "")
    ]

    private func context(_ fields: [CustomField] = [], types: [ItemType] = types) -> FormContext {
        FormContext(currency: "EUR", types: types, fields: fields)
    }

    private func form(_ context: FormContext, _ change: (inout FormValues) -> Void = { _ in }) -> ItemForm {
        var form = ItemForm(new: UUID(), area: "a1", currency: "EUR")
        form.fill(in: context)
        change(&form.values)
        return form
    }

    private func item(_ record: JSONObject) throws -> ItemForm {
        try ItemForm(item: ["data": ["id": "1", "attributes": .object(record)]], currency: "EUR")
    }

    // MARK: - The order of problems

    @Test
    func theFirstProblemInTheOrderOfTheFormCounts() {
        let context = context([.sample("size", .number), .sample("deposit", .money)])
        var form = ItemForm(new: UUID(), currency: "EUR")
        form.values.quantity = ""
        form.values.type("many", into: context.fields[0], usual: "EUR")
        form.values.type("10", into: context.fields[1], usual: "EUR")
        form.values.setCurrency("e", ofCustom: "deposit")
        form.values.price = "cheap"
        form.values.currency = "CZ"
        form.values.value = "much"
        form.values.webLinks = "https://a.example\nshop"
        var found: [FormField?] = []
        func next(_ repair: (inout ItemForm) -> Void) {
            found.append(form.firstProblem(in: context))
            repair(&form)
        }

        next { $0.values.name = "Drill" }
        next { $0.values.type = "tools" }
        next { $0.values.quantity = "2" }
        next { $0.values.type("1 200", into: context.fields[0], usual: "EUR") }
        next { $0.values.setCurrency("usd", ofCustom: "deposit") }
        next { $0.values.price = "10" }
        next { $0.values.currency = "CZK" }
        next { $0.values.value = "" }
        next { $0.values.value = "0,40" }
        next { $0.values.webLinks = "https://a.example\n\nhttps://b.example" }

        #expect(
            found == [
                .name, .type, .quantity, .custom("size"), .customCurrency("deposit"), .price, .currency, .value,
                .value, .webLinks
            ]
        )
        #expect(form.firstProblem(in: context) == nil)
    }

    @Test
    func aPriceInAnotherCurrencyNeedsTheWorth() throws {
        let context = context()
        #expect(form(context) { $0.price = "10" }.problem(of: .value, in: context) == nil)
        #expect(
            form(context) { ($0.price, $0.currency) = ("10", "USD") }.problem(of: .value, in: context) == .valueNeeded
        )
        #expect(form(context) { $0.currency = "USD" }.problem(of: .value, in: context) == nil)

        // An unchanged price has its conversion.
        var old = try item([
            "original_price": "10", "original_price_currency": "USD", "converted_original_price": "9"
        ])
        #expect(old.problem(of: .value, in: context) == nil)
        old.values.price = "11"
        #expect(old.problem(of: .value, in: context) == .valueNeeded)

        // Without one, the server refuses to forget the worth.
        var worth = try item(["original_price": "10", "original_price_currency": "USD", "current_price": "9"])
        #expect(worth.problem(of: .value, in: context) == nil)
        worth.values.value = ""
        #expect(worth.problem(of: .value, in: context) == .valueNeeded)
        // An item that waits for a review can lack it, and must stay editable.
        let marked = try item(["original_price": "10", "original_price_currency": "USD"])
        #expect(marked.problem(of: .value, in: context) == nil)
    }

    /// The database has no room for it, and its error would look as if the item could be there.
    @Test
    func aPriceHasALongestForm() {
        let context = context()
        #expect(form(context) { $0.price = "9 999 999 999 999" }.problem(of: .price, in: context) == nil)
        #expect(
            form(context) { $0.value = "10 000 000 000 000" }.problem(of: .value, in: context)
                == .value(.digits, limits: [13, 2])
        )
    }

    @Test
    func aPriceOfADraftIsUnclearUntilSomebodyTypesIt() throws {
        let context = context()
        var draft = ItemForm(
            draft: ItemDraft(id: "d1", revision: 1, item: nil, values: ["original_price": "1,234", "name": "Drill"]),
            currency: "EUR"
        )
        #expect(draft.problem(of: .price, in: context) == .value(.amount))
        draft.values.price = "1,23"
        draft.values.price = "1,234"
        #expect(draft.problem(of: .price, in: context) == nil)
    }

    @Test
    func aTextThatIsOnlyBegunIsNoMistakeYet() {
        let context = context([.sample("size", .number), .sample("site", .url)])
        func canBecomeValid(_ field: FormField, _ change: (inout FormValues) -> Void) -> Bool {
            form(context, change).canBecomeValid(field, in: context)
        }
        #expect(canBecomeValid(.price) { $0.price = "1 2" })
        #expect(!canBecomeValid(.price) { $0.price = "1200 5" })
        #expect(canBecomeValid(.webLinks) { $0.webLinks = "https://a.example\nht" })
        #expect(!canBecomeValid(.webLinks) { $0.webLinks = "https://a.example\nshop." })
        #expect(canBecomeValid(.custom("size")) { $0.type("-", into: context.fields[0], usual: "EUR") })
        #expect(!canBecomeValid(.custom("size")) { $0.type("many", into: context.fields[0], usual: "EUR") })
        #expect(canBecomeValid(.custom("site")) { $0.custom["site"] = .value("https:/") })
    }

    // MARK: - Texts

    @Test
    func theLimitsNeverCutAnEmoji() {
        var values = FormValues()
        values.name = String(repeating: "a", count: 253) + "👨‍👩‍👧"
        #expect(values.name == String(repeating: "a", count: 253))
        values.name = String(repeating: "a", count: 250) + "👨‍👩‍👧b"
        #expect(values.name.unicodeScalars.count == 255)
        values.shortName = String(repeating: "🇨🇿", count: 30)
        #expect(values.shortName == String(repeating: "🇨🇿", count: 20))
        values.warrantyNotes = String(repeating: "é", count: 1200)
        #expect(values.warrantyNotes.count == 1000)
    }

    @Test
    func whatDoesNotBelongInAFieldDisappears() {
        var values = FormValues()
        values.quantity = "12 pieces"
        values.currency = "čzk1x"
        #expect(values.quantity == "12")
        #expect(values.currency == "ZKX")
    }

    /// Two people at a text of the server, which cuts nothing.
    @Test
    func theShortNameFollowsTheNameUntilThereIsAnother() throws {
        let long = "A lamp for the desk in the room upstairs, green"
        let follows = try item(["name": .text(long), "short_name": "A lamp for the desk in the room upstairs"])
        let own = try item(["name": .text(long), "short_name": "Lamp"])

        #expect(follows.values.shortName == "")
        #expect(!follows.values.hasMore)
        #expect(own.values.shortName == "Lamp")
        #expect(own.values.hasMore)
    }

    // MARK: - Types and custom fields

    private static let color = CustomField.sample("color", .text, for: ["t1": "red", "t2": .null])
    private static let length = CustomField.sample("length", .number, for: ["t1": .null])
    private static let note = CustomField.sample("note", .text)

    @Test
    func aNewItemStartsWithTheUsualTypeAndItsValues() {
        let context = context([Self.color, Self.length, Self.note])
        var form = ItemForm(new: UUID(), area: "a1", currency: "EUR")
        // The lists are not there yet.
        form.fill(in: FormContext(currency: "EUR", types: [], fields: []))
        #expect(form.values.type.isEmpty)
        form.fill(in: context)

        #expect(form.values.type == "other")
        #expect(form.values.area == "a1")
        #expect(!form.isEdited)
        #expect(form.fields(in: context).map(\.id) == ["color", "note"])

        form.values.type = "tools"
        form.fill(in: context)
        #expect(form.isEdited)
        #expect(form.fields(in: context).map(\.id) == ["color", "length", "note"])
        #expect(form.values.typed("color") == "red")
        #expect(ItemForm.first(of: [Self.types[0]]) == "tools")
    }

    @Test
    func aValueStaysWhenTheTypeChanges() {
        let context = context([Self.color, Self.length])
        var form = form(context) { $0.type("12", into: Self.length, usual: "EUR") }
        form.values.custom["color"] = .value("blue")
        form.values.type = "tools"
        form.fill(in: context)
        #expect(form.values.typed("color") == "blue")
        form.values.type = "other"
        form.fill(in: context)

        // The length does not belong to the type, and nothing that somebody has typed goes away.
        #expect(form.fields(in: context).map(\.id) == ["color", "length"])
    }

    @Test
    func anItemKeepsWhatItHasUntilItsTypeChanges() throws {
        let context = context([Self.color])
        var form = try item(["type": "tools", "name": "Drill"])
        form.fill(in: context)
        #expect(form.values.custom.isEmpty)
        #expect(!form.isEdited)
        form.values.type = "other"
        form.fill(in: context)
        form.values.type = "tools"
        form.fill(in: context)
        #expect(form.values.typed("color") == "red")
    }

    @Test
    func aTypeThatTheAppDoesNotKnowIsKeptInAnItem() throws {
        var form = try item(["type": "gone", "name": "Drill"])
        form.fill(in: context())
        #expect(form.values.type == "gone")
        #expect(form.firstProblem(in: context()) == nil)
    }

    @Test
    func aValueOfAnUnknownFieldAsksForTheListAgain() throws {
        let select = CustomField.sample("state", .select, options: ["new"])
        let form = try item(["custom_fields": ["state": "new"]])
        let newer = try item(["custom_fields": ["state": "worn"]])
        #expect(form.hasUnknownField(in: context()))
        #expect(!form.hasUnknownField(in: context([select])))
        // Somebody has added a choice.
        #expect(newer.hasUnknownField(in: context([select])))
        #expect(try !item(["custom_fields": ["state": .null]]).hasUnknownField(in: context()))
    }

    @Test
    func aTypedValueIsInTheFormAlsoWithoutTheList() {
        let known = context([Self.length])
        let form = form(known) {
            $0.name = "Drill"
            $0.type("many", into: Self.length, usual: "EUR")
        }

        #expect(form.fields(in: context()).map(\.kind) == [.number])
        #expect(form.firstProblem(in: context()) == .custom("length"))
    }

    @Test
    func theCurrencyOfAnAmount() throws {
        let deposit = CustomField.sample("deposit", .money)
        var web = FormValues(
            ["custom_fields": ["deposit": ["value": "1,200", "currency": ""]]], currency: "EUR", isDraft: true
        )
        #expect(web.typed("deposit") == "1,200")
        #expect(web.currency(ofCustom: "deposit") == nil)
        web.setCurrency("us", ofCustom: "deposit")
        web.setCurrency("usd", ofCustom: "deposit")
        // Only the currency is new. The amount can still mean two.
        #expect(web.customValues(in: context([deposit])) == ["deposit": ["amount": "1,200", "currency": "USD"]])
        web.type("1,200", into: deposit, usual: "EUR")
        #expect(web.customValues(in: context([deposit])) == ["deposit": ["amount": "1.200", "currency": "USD"]])
    }

    // MARK: - On the device

    @Test
    func aFormIsTheSameAfterARestart() throws {
        let context = context([Self.color, .sample("deposit", .money)])
        var form = try item([
            "name": "Drill", "custom_fields": ["color": "red", "deposit": ["amount": 10.50, "currency": "EUR"]],
            "original_price": "1.50"
        ])
        form.values.type("1 2", into: context.fields[1], usual: "EUR")
        form.files = [FormFile(try Attachment(["id": "f1", "attributes": ["mime_type": "image/jpeg"]]))]
        form.draft = ItemDraft(id: "d1", revision: 3, item: nil, values: ["future": 1.50])

        #expect(try JSONDecoder().decode(ItemForm.self, from: JSONEncoder().encode(form)) == form)
    }
}

extension ItemForm {
    /// The type that a new item gets.
    fileprivate static func first(of types: [ItemType]) -> String {
        var form = ItemForm(new: UUID(), currency: "EUR")
        form.fill(in: FormContext(currency: "EUR", types: types, fields: []))
        return form.values.type
    }
}
