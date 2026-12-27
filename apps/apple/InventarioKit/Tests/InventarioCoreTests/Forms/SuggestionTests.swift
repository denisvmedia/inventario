import Foundation
import Testing

@testable import InventarioCore

/// What the recognition may put into a form.
struct SuggestionTests {
    private let context = FormContext(
        currency: "EUR",
        types: [
            ItemType(id: "t1", slug: "tools", name: "Tools", icon: ""),
            ItemType(id: "t2", slug: "other", name: "Other", icon: "")
        ],
        fields: []
    )
    private let tags = [ItemTag(id: "g1", slug: "power-tools", label: "Power tools", color: nil, itemCount: 1)]
    private let drill = ScannedProduct(values: [
        "name": "Cordless drill", "brand": "Acme", "model": "D-18", "serial_number": "SN 1", "comments": "With a case",
        "type": "tools", "quantity": 2, "original_price": 129.5, "original_price_currency": "czk",
        "purchase_date": "2026-03-01", "warranty_expires_at": "2028-03-01T00:00:00Z", "short_name": "Drill",
        "tags": ["POWER TOOLS", "red", "Red"], "urls": ["https://shop.example/drill", "shop"]
    ])

    private func form(_ change: (inout FormValues) -> Void = { _ in }) -> ItemForm {
        var form = ItemForm(new: UUID(), currency: "EUR")
        form.fill(in: context)
        return typed(form, change)
    }

    /// Changes values as the person does.
    private func typed(_ form: ItemForm, _ change: (inout FormValues) -> Void) -> ItemForm {
        var next = form
        change(&next.values)
        next.note(changesSince: form.values)
        return next
    }

    private func using(_ products: ScannedProduct..., in form: ItemForm, focus: FormField? = nil) -> ItemForm {
        var form = form
        form.use(0, of: products, in: context, tags: tags, focus: focus)
        return form
    }

    @Test
    func aProductFillsAnEmptyForm() {
        let form = using(drill, in: form())

        let values = form.values
        #expect([values.name, values.brand, values.model, values.serial, values.notes]
            == ["Cordless drill", "Acme", "D-18", "SN 1", "With a case"])
        #expect([values.type, values.quantity, values.price, values.currency] == ["tools", "2", "129.5", "CZK"])
        #expect([values.purchased, values.warranty, values.shortName] == ["2026-03-01", "2028-03-01", "Drill"])
        #expect(values.tags == ["power-tools", "red"])
        #expect(values.webLinks == "https://shop.example/drill")
        #expect(form.recognized?.state == .done)
        #expect(form.recognized?.suggested == [
            .name, .brand, .model, .serial, .notes, .type, .quantity, .price, .currency, .purchased, .warranty,
            .shortName, .tags, .webLinks
        ])
    }

    @Test
    func whatThePersonHasWrittenStays() {
        let form = using(drill, in: form {
            $0.name = "My drill"
            $0.quantity = "3"
            $0.tags = ["mine", "red"]
            $0.webLinks = "https://mine.example\n"
        })

        #expect(form.values.name == "My drill")
        #expect(form.values.quantity == "3")
        #expect(form.values.tags == ["mine", "red", "power-tools"])
        #expect(form.values.webLinks == "https://mine.example\nhttps://shop.example/drill")
        #expect(form.values.brand == "Acme")
        #expect(form.recognized?.suggested.isDisjoint(with: [.name, .quantity]) == true)
    }

    /// The form begins with one piece of the type "Other", and choosing that is a choice.
    @Test
    func aChoiceOfWhatWasThereBeforeStays() {
        var chosen = form()
        chosen.note(writtenIn: [.type])

        #expect(using(drill, in: chosen).values.type == "other")
        #expect(using(drill, in: form()).values.type == "tools")
    }

    @Test
    func anotherProductReplacesOnlySuggestions() {
        var form = using(drill, in: form())
        form = typed(form) {
            $0.brand = "Bosch"
            $0.tags.append("mine")
        }
        let lamp = ScannedProduct(values: ["name": "Lamp", "brand": "Glow", "tags": ["light"]])

        form.use(1, of: [drill, lamp], in: context, tags: tags)

        #expect(form.values.name == "Lamp")
        #expect(form.values.brand == "Bosch")
        // What the lamp lacks goes back to the beginning.
        #expect([form.values.model, form.values.price, form.values.shortName] == ["", "", ""])
        #expect([form.values.type, form.values.quantity, form.values.currency] == ["other", "1", "EUR"])
        #expect(form.values.tags == ["mine", "light"])
        #expect(form.values.webLinks == "")
        #expect(form.recognized?.suggested == [.name, .tags])
        #expect(form.recognized?.chosen == 1)
    }

    /// A key and an answer can come at the same moment, and a text must not appear between two keys.
    @Test
    func theFieldWithTheKeyboardWaits() {
        var form = using(drill, in: form(), focus: .name)
        #expect(form.values.name == "")
        #expect(form.pendingSuggestion(for: .name, in: context) == "Cordless drill")
        #expect(form.values.brand == "Acme")

        let named = typed(form) { $0.name = "M" }
        var left = named
        left.suggest(leaving: .name, in: context)
        #expect(left.values.name == "M")

        form.suggest(leaving: .name, in: context)
        #expect(form.values.name == "Cordless drill")
        #expect(form.recognized?.suggested.contains(.name) == true)
    }

    @Test
    func aFieldThatThePersonHasClearedStaysEmptyWhenTheyLeaveIt() {
        var form = using(drill, in: form())
        form = typed(form) { $0.brand = "" }

        form.suggest(leaving: .brand, in: context)

        #expect(form.values.brand == "")
        #expect(form.pendingSuggestion(for: .brand, in: context) == "")
    }

    @Test
    func aTextIsAsLongAsTheServerTakesIt() {
        let long = JSONValue.text(String(repeating: "ž", count: 300))
        let form = using(
            ScannedProduct(values: ["name": long, "brand": long, "model": long, "short_name": long, "tags": [long]]),
            in: form()
        )

        #expect(form.values.name.count == 255)
        #expect(form.values.brand.count == 100)
        #expect(form.values.model.count == 100)
        #expect(form.values.shortName.count == 40)
        #expect(form.values.tags.map(\.count) == [64])
    }

    @Test(arguments: [
        ("type", "boats"), ("quantity", 0), ("quantity", -1), ("quantity", "two"), ("quantity", 1_000_000_000_000),
        ("original_price", "-5"), ("original_price", "a lot"), ("original_price", "1,200"),
        ("purchase_date", "yesterday"), ("purchase_date", "2026-02-30"), ("urls", ["ftp://a.example", "nothing"]),
        ("original_price_currency", "USD")
    ] as [(String, JSONValue)])
    func aValueThatDoesNotFitIsLeftOut(name: String, value: JSONValue) {
        let empty = form()
        let form = using(ScannedProduct(values: ["brand": "Acme", name: value]), in: empty)

        var expected = empty.values
        expected.brand = "Acme"
        #expect(form.values == expected)
        #expect(form.recognized?.suggested == [.brand])
    }

    @Test
    func aWholeQuantityCanBeWrittenAsADecimal() throws {
        let product = ScannedProduct(values: try JSONValue(json: Data(#"{"quantity": 3.0}"#.utf8)).object)

        #expect(using(product, in: form()).values.quantity == "3")
    }

    @Test
    func aPriceWithoutACurrencyIsInTheOneOfTheInventory() {
        #expect(using(ScannedProduct(values: ["original_price": 5]), in: form()).values.currency == "EUR")
        // The person has said in which currency they pay.
        let dollars = form { $0.currency = "USD" }
        #expect(using(ScannedProduct(values: ["original_price": 5]), in: dollars).values.price == "5")
        #expect(using(drill, in: dollars).values.price == "")
        #expect(using(drill, in: dollars).values.currency == "USD")
    }

    @Test
    func aPriceOfThePersonKeepsItsCurrency() {
        let form = using(drill, in: form { $0.price = "10" })

        #expect([form.values.price, form.values.currency] == ["10", "EUR"])
    }

    /// Only the same request again tells whether the item is there, so nothing may change.
    @Test
    func aFormThatWaitsForItsAnswerStaysAsItWasSent() {
        var form = form { $0.name = "Drill" }
        form.isPromoting = true

        #expect(using(drill, in: form) == form)
    }

    @Test
    func aFormOfTheVersionBeforeCanBeRead() throws {
        var form = using(drill, in: form())
        #expect(try JSONDecoder().decode(ItemForm.self, from: JSONEncoder().encode(form)) == form)

        form.recognized = nil
        form.written = nil
        let old = try JSONEncoder().encode(form)
        #expect(!String(bytes: old, encoding: .utf8)!.contains("recognized"))
        #expect(try JSONDecoder().decode(ItemForm.self, from: old) == form)
    }
}
