import Foundation

@testable import InventarioCore

final class CustomFieldVectors: VectorRunner {
    override static var file: String { "custom-fields.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "valid":
            let values = try vector.value("values").json
            return .flag(try fields(vector).allSatisfy { $0.problem(in: values[$0.id]) == nil })
        case "problem":
            let field = try field(vector.value("field").json)
            return VectorValue(field.problem(in: try vector.value("values").json[field.id])?.rawValue)
        case "limits":
            return .list(try kind(vector).limits.map { .number(Decimal($0)) })
        case "can become valid":
            let field = try field(["id": "field", "type": .text(try vector.text("type"))])
            return .flag(field.canBecomeValid(try vector.text("typed")))
        case "draft":
            let values = try vector.value("values").json.object
            return try VectorValue(
                .object(CustomField.values(values, of: fields(vector), currency: try vector.text("currency")))
            )
        case "sent":
            let currency = vector.has("currency") ? try vector.text("currency") : ""
            return try VectorValue(try kind(vector).sent(try vector.text("typed"), currency: currency))
        case "options":
            return try editedOptions(vector)
        case "defaults":
            var values = try vector.value("values").json.object
            for (id, value) in CustomField.defaults(try fields(vector), for: try vector.text("type"), in: values) {
                values[id] = value
            }
            return try VectorValue(.object(values))
        default:
            throw vector.unknownRule
        }
    }

    private static func kind(_ vector: VectorCase) throws -> CustomFieldKind {
        let name = try vector.text("type")
        guard let kind = CustomFieldKind(rawValue: name) else { throw VectorProblem("there is no kind \(name)") }
        return kind
    }

    private static func fields(_ vector: VectorCase) throws -> [CustomField] {
        try vector.value("fields").json.list.map(field)
    }

    /// The vectors have the attributes of a field next to its id.
    private static func field(_ row: JSONValue) throws -> CustomField {
        try CustomField(["id": row["id"], "attributes": row])
    }

    private static func editedOptions(_ vector: VectorCase) throws -> VectorValue {
        var definition = FieldDefinition(nil, currency: "")
        definition.kind = .select
        definition.savedChoices = try vector.list("before").map(pair)
        if vector.has("remove") {
            let removed = try vector.texts("remove")
            definition.savedChoices.removeAll { removed.contains($0.id) }
        }
        if vector.has("up") {
            for id in try vector.texts("up") { definition.moveChoice(id, by: -1) }
        }
        let written = try vector.texts("written")
        let count = definition.savedChoices.count
        guard written.count >= count else { throw VectorProblem("a saved choice has no label") }
        for index in definition.savedChoices.indices { definition.savedChoices[index].label = written[index] }
        definition.choices = written.dropFirst(count).joined(separator: "\n")
        return .list(definition.options.map { .list([VectorValue($0.id), .text($0.label)]) })
    }

    private static func pair(_ value: VectorValue) throws -> FieldDefinition.SavedChoice {
        guard case .list(let pair) = value, case .text(let id) = pair.first, case .text(let label) = pair.last else {
            throw VectorProblem("a choice is no pair of texts")
        }
        return FieldDefinition.SavedChoice(id: id, label: label)
    }
}
