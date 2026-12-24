import Foundation
import InventarioCore

final class FailureVectors: VectorRunner {
    override static var file: String { "failures.json" }

    override static var every: [String: [String]] { ["failure": Failure.allCases.map(name)] }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        switch vector.rule {
        case "refusal":
            let answer = switch try vector.value("answer") {
            case .text(let text): Data(text.utf8)
            case let value: value.json.json
            }
            let status = NSDecimalNumber(decimal: try vector.number("status")).intValue
            return .text(name(Failure(status: status, answer: answer)))
        case "text":
            let text = try vector.text("failure")
            guard let failure = Failure.allCases.first(where: { name($0) == text }) else {
                throw VectorProblem("there is no failure \(text)")
            }
            return .text(failure.textKey)
        default:
            throw vector.unknownRule
        }
    }

    /// The vectors write the names with a capital letter.
    private static func name(_ failure: Failure) -> String {
        let name = "\(failure)"
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}
