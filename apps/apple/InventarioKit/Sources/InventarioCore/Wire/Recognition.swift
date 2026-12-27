import Foundation

/// Where the settings of the recognition come from.
public enum RecognitionMode: String, CaseIterable, Sendable {
    case inherit, custom, off
}

/// How much a model thinks. The first one leaves it to the provider.
public enum RecognitionEffort: String, CaseIterable, Sendable {
    case usual = ""
    case minimal, low, medium, high, xhigh, max
}

/// What the server takes for one recognition.
public enum ScanLimit {
    public static let files = 5
    public static let bytesOfFile = 10 * 1024 * 1024
}

/// One product that the recognition found, with the suggested value of each field.
public struct ScannedProduct: Sendable, Equatable, Codable {
    public let values: JSONObject

    public var name: String { values["name"]?.text ?? "" }
    public var brand: String { values["brand"]?.text ?? "" }
    /// The slug of an item type. The inventory can lack it.
    public var type: String { values["type"]?.text ?? "" }
    /// The currency can be blank.
    public var price: (amount: Decimal, currency: String)? {
        guard let amount = JSONNumber(text: values["original_price"]?.text ?? "")?.decimal else { return nil }
        return (amount, values["original_price_currency"]?.text.uppercased() ?? "")
    }

    /// The products in an answer, without the fields that were not found.
    public static func products(in answer: JSONValue) -> [ScannedProduct] {
        let attributes = answer["data"]["attributes"]
        let several = attributes["items"].list.map { $0["fields"] }.filter { !$0.isNull }
        return (several.isEmpty ? [attributes["fields"]] : several).map { fields in
            var values = JSONObject()
            fields.object.forEach { name, guess in
                if !guess["value"].isNull { values[name] = guess["value"] }
            }
            return ScannedProduct(values: values)
        }.filter { $0.values.count > 0 }
    }
}
