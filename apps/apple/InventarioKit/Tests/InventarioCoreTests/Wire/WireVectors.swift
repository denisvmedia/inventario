import Foundation

@testable import InventarioCore

final class WireVectors: VectorRunner {
    override static var file: String { "wire.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "rows":
            let answer = try vector.value("answer").json
            return (try? answer.rows()).map { VectorValue($0.map { $0["id"].text }) } ?? .null
        case "products":
            let products = ScannedProduct.products(in: try vector.value("answer").json)
            return .list(try products.map {
                .object(["name": .text($0.name), "values": try VectorValue(.object($0.values))])
            })
        case "worth":
            let prices = ItemPrices(try vector.value("item").json)
            return VectorValue(prices.worth(in: try vector.text("currency")).map { "\($0)" })
        case "web links":
            return VectorValue(ItemFields.webLinks(in: try vector.value("values").json))
        case "file":
            let file = try Attachment(vector.value("file").json)
            return .object(["title": .text(file.title), "backup": .flag(file.isBackup)])
        case "item type":
            let type = try ItemType(vector.value("row").json)
            return .object(["slug": .text(type.slug), "name": .text(type.name)])
        case "cut":
            return .text(try vector.text("text").cut(to: NSDecimalNumber(decimal: vector.number("limit")).intValue))
        case "kept fields":
            return VectorValue(ItemFields.writable)
        case "edit", "new", "draft":
            return try VectorValue(.object(sent(by: vector)))
        default:
            throw vector.unknownRule
        }
    }

    private static func sent(by vector: VectorCase) throws -> JSONObject {
        let form = try form(vector.part("form"))
        switch vector.rule {
        case "edit":
            return form.edit(of: try vector.value("item").json.object)
        case "new":
            let draft = try vector.value("draft").json.object
            return form.new(type: try vector.text("type"), currency: try vector.text("currency"), draft: draft)
        default:
            return form.draft(type: try vector.text("type"), existing: try vector.value("draft").json.object)
        }
    }

    private static func form(_ form: VectorInput) throws -> ItemFields {
        func text(_ name: String) throws -> String { form.has(name) ? try form.text(name) : "" }
        var fields = ItemFields()
        fields.name = try text("name")
        fields.brand = try text("brand")
        fields.model = try text("model")
        fields.serial = try text("serial")
        fields.comments = try text("comments")
        if form.has("area") { fields.area = try form.textOrNil("area") }
        if form.has("count") { fields.count = NSDecimalNumber(decimal: try form.number("count")).intValue }
        if form.has("purchase") { fields.purchase = try purchase(form.part("purchase")) }
        if form.has("more") { fields.more = try more(form.part("more")) }
        return fields
    }

    private static func purchase(_ form: VectorInput) throws -> ItemFields.Purchase {
        var purchase = ItemFields.Purchase()
        purchase.price = try form.text("price")
        purchase.currency = try form.text("currency")
        purchase.value = try form.text("value")
        purchase.date = try form.text("date")
        purchase.warranty = try form.text("warranty")
        if form.has("keepConversion") { purchase.keepsConversion = try form.flag("keepConversion") }
        return purchase
    }

    private static func more(_ form: VectorInput) throws -> ItemFields.More {
        var more = ItemFields.More()
        more.shortName = try form.text("shortName")
        more.tags = try form.texts("tags")
        more.seller = try form.text("seller")
        more.warrantyNotes = try form.text("warrantyNotes")
        more.serials = try form.texts("serials")
        more.partNumbers = try form.texts("partNumbers")
        more.urls = try form.texts("urls")
        more.custom = try form.value("custom").json.object
        return more
    }
}
