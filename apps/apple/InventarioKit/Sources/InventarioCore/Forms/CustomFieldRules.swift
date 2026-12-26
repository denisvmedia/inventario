import Foundation

extension CustomFieldKind {
    /// The most that the server takes: digits before and after the decimal point, or characters.
    public var limits: [Int] {
        switch self {
        case .number: [15, 10]
        case .money: [13, 2]
        case .text: [200]
        case .longText: [10_000]
        case .url: [2048]
        case .date, .boolean, .select, .itemLink: []
        }
    }

    /// What the server gets for a text that was typed, or found in a draft. Null clears the value. A blank `currency`
    /// is one that was cleared.
    func sent(_ text: String, currency: String, isDrafted: Bool = false) -> JSONValue {
        guard !text.isBlank else { return .null }
        return switch self {
        case .money: ["amount": .text(text.asNumber(isDrafted: isDrafted)), "currency": JSONValue(orNull: currency)]
        case .number: .text(text.asNumber(isDrafted: isDrafted))
        default: .text(text)
        }
    }
}

extension CustomField {
    /// Why the server would refuse this value. Nil for one that fits, as a field without a value does.
    public func problem(in value: JSONValue) -> FieldProblem? {
        guard !value.isNull else { return nil }
        let text = value.text
        switch kind {
        // The spaces around a text do not count, those of a long text do.
        case .text: return isTooLong(text.trimmed)
        case .longText: return isTooLong(text)
        case .url: return text.isWebAddress ? isTooLong(text.trimmed) : .webAddress
        case .number: return digits(of: text)
        case .money:
            return digits(of: value["amount"].text) ?? (value["currency"].text.count == 3 ? nil : .shortCurrency)
        case .date: return Day(text) == nil || text.hasPrefix("0000") ? .choice : nil
        case .boolean: return value.flag == nil ? .choice : nil
        case .select: return options.contains { $0.id == text } ? nil : .choice
        case .itemLink, nil: return nil
        }
    }

    private func isTooLong(_ text: String) -> FieldProblem? {
        text.unicodeScalars.count > kind?.limits.first ?? .max ? .length : nil
    }

    private func digits(of text: String) -> FieldProblem? {
        guard let number = PlainDecimal(text), let limits = kind?.limits else { return .amount }
        return number.whole.count > limits[0] || number.decimals.count > limits[1] ? .digits : nil
    }

    /// Whether typing on can still make this text fit.
    public func canBecomeValid(_ typed: String) -> Bool {
        guard let kind else { return true }
        return typed.canBecome { problem(in: kind.sent($0, currency: "AAA")) == nil }
    }

    /// Whether an item of this type with this value has the field in its form. A value never hides.
    func isShown(for type: ItemType?, with value: JSONValue) -> Bool {
        templates.isEmpty || !value.isNull || templates.contains { $0.itemType == type?.id }
    }

    /// The values that the type `type` gives to fields without one. The fields that have a value keep it.
    static func defaults(
        _ fields: [CustomField], for type: String, in values: JSONObject
    ) -> [CustomField.ID: JSONValue] {
        var found: [CustomField.ID: JSONValue] = [:]
        for field in fields {
            guard let start = field.templates.first(where: { $0.itemType == type })?.defaultValue, !start.isNull,
                values[field.id]?.isEmpty ?? true
            else { continue }
            found[field.id] = start
        }
        return found
    }

    /// The values of an item or a draft in the form that the server takes for an item. The web form saves the text of
    /// an input with a currency, `{value, currency}`, in a draft, and nobody checks a draft. A text that does not fit
    /// its field stays, and so does the value of a field that is not in `fields`.
    static func values(_ stored: JSONObject, of fields: [CustomField], currency: String) -> JSONObject {
        var values = stored
        for field in fields {
            guard let value = stored[field.id], !value.isNull else { continue }
            values[field.id] = field.value(from: value, currency: currency)
        }
        return values
    }

    func value(from stored: JSONValue, currency usual: String) -> JSONValue {
        guard let kind else { return stored }
        let entry: JSONObject
        switch stored {
        case .null, .list: return stored
        // An item can have an empty text. For the other kinds a blank text is no value.
        case .text(let text) where text.isBlank && (kind == .text || kind == .longText): return stored
        case .object(let object): entry = object
        case .flag, .number, .text: entry = ["value": stored]
        }
        guard let name = ["value", "amount"].first(where: { entry[$0] != nil }), let content = entry[name] else {
            return stored
        }
        let text = if case .number(let number) = content { number.decimal.map { "\($0)" } ?? "" } else { content.text }
        if kind == .boolean, let flag = Bool(text) { return .flag(flag) }
        var currency = entry["currency"]?.text ?? ""
        // The web form names no currency until somebody chooses one. Elsewhere an empty one has been cleared.
        if currency.isBlank, name == "value" || entry["currency"] == nil { currency = usual }
        return kind.sent(text, currency: currency, isDrafted: true)
    }

    /// Matches the written choices of a list to the ones there were: by the text first, then a renamed one by its
    /// place. The id of a new choice is nil.
    static func ids(
        of written: [String], among before: [(id: String, label: String)]
    ) -> [(id: String?, label: String)] {
        let known = Dictionary(before.map { ($0.label, $0.id) }) { $1 }
        var taken = Set(written.compactMap { known[$0] })
        return written.enumerated().map { place, label in
            let renamed = written.count >= before.count && place < before.count ? before[place].id : nil
            let id = known[label] ?? renamed.flatMap { taken.contains($0) ? nil : $0 }
            if let id { taken.insert(id) }
            return (id, label)
        }
    }
}

extension JSONValue {
    /// Whether nothing is in it, or only space.
    fileprivate var isEmpty: Bool {
        switch self {
        case .null: true
        case .text(let text): text.isBlank
        case .flag, .number, .list, .object: false
        }
    }
}

/// What a form holds for a custom field.
public enum CustomEntry: Sendable, Equatable, Codable {
    /// A value as the server has it, or as the person has chosen it. Null is a field that they have cleared.
    case value(JSONValue)
    /// A number as it was typed. It stays so until it is saved, because `1 2` can become `1 200`.
    case number(String)
    /// An amount as it was typed. `isDrafted` is for one from a draft of which the person has only changed the
    /// currency.
    case money(String, currency: String, isDrafted: Bool)
}

extension CustomEntry {
    /// The value for the server. `field` is nil while the app does not know it.
    func sent(of field: CustomField?, currency: String) -> JSONValue {
        switch self {
        case .value(let value): field?.value(from: value, currency: currency) ?? value
        case .number(let text): CustomFieldKind.number.sent(text, currency: "")
        case .money(let text, let currency, let isDrafted):
            CustomFieldKind.money.sent(text, currency: currency, isDrafted: isDrafted)
        }
    }

    /// The kind that a typed entry has also when the list of the fields is missing.
    var kind: CustomFieldKind? {
        switch self {
        case .value: nil
        case .number: .number
        case .money: .money
        }
    }
}
