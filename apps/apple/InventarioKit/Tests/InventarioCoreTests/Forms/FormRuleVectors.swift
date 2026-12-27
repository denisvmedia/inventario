import Foundation

@testable import InventarioCore

final class FormRuleVectors: VectorRunner {
    override static var file: String { "form-rules.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "problem":
            return VectorValue(try line(vector).problem(in: try vector.text("value"))?.rawValue)
        case "can become valid":
            return .flag(try line(vector).canBecomeValid(try vector.text("value")))
        case "ready":
            let values = try vector.raw("values").mapValues { value in
                guard case .text(let text) = value else { throw VectorProblem("a value is not a text") }
                return text
            }
            return .flag(FormLine.isReady(try vector.parts("lines").map(line), with: values))
        default:
            throw vector.unknownRule
        }
    }

    private static func line(_ input: VectorInput) throws -> FormLine {
        let name = input.has("kind") ? try input.text("kind") : "text"
        guard let kind = FormLine.Kind(rawValue: name) else { throw VectorProblem("there is no kind \(name)") }
        let condition = input.has("shownWhen") ? try input.raw("shownWhen") : [:]
        return FormLine(
            input.has("key") ? try input.text("key") : "line", kind,
            isRequired: input.has("required") ? try input.flag("required") : false
        ) { values in
            condition.allSatisfy { name, value in values[name].map { VectorValue.text($0) == value } ?? false }
        }
    }
}
