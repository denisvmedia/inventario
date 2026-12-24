import Foundation

/// Answers the cases of one file in apps/parity/vectors with the code of the app.
///
/// The tests find every subclass in this target, so a new runner needs no change anywhere else but in
/// the manifest:
///
///     final class AmountVectors: VectorRunner {
///         override class var file: String { "amounts.json" }
///
///         override class func answer(_ vector: VectorCase) throws -> VectorValue {
///             VectorValue(Amount(try vector.text("text"))?.sent)
///         }
///     }
class VectorRunner: NSObject {
    class var file: String { "" }

    class func answer(_ vector: VectorCase) throws -> VectorValue {
        throw VectorProblem("\(self) has no answer")
    }
}

struct VectorProblem: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// A case with the values it gives to the rule. It remembers which of them the runner has used.
final class VectorCase {
    let name: String
    /// Which of the rules of its file the case is about.
    let rule: String
    private let input: [String: VectorValue]
    private var used: Set<String> = []

    init(name: String, rule: String, input: [String: VectorValue]) {
        self.name = name
        self.rule = rule
        self.input = input
    }

    var unused: [String] { Set(input.keys).subtracting(used).sorted() }

    /// The error for a rule that the runner does not know.
    var unknownRule: VectorProblem { VectorProblem("there is no runner for the rule \"\(rule)\"") }

    func value(_ key: String) throws -> VectorValue {
        guard let value = input[key] else { throw VectorProblem("the input has no \(key)") }
        used.insert(key)
        return value
    }

    func text(_ key: String) throws -> String {
        guard case .text(let text) = try value(key) else { throw VectorProblem("\(key) is not a text") }
        return text
    }

    func textOrNil(_ key: String) throws -> String? {
        try value(key) == .null ? nil : text(key)
    }

    func number(_ key: String) throws -> Decimal {
        guard case .number(let number) = try value(key) else { throw VectorProblem("\(key) is not a number") }
        return number
    }

    func flag(_ key: String) throws -> Bool {
        guard case .flag(let flag) = try value(key) else { throw VectorProblem("\(key) is not true or false") }
        return flag
    }

    func list(_ key: String) throws -> [VectorValue] {
        guard case .list(let list) = try value(key) else { throw VectorProblem("\(key) is not a list") }
        return list
    }

    func texts(_ key: String) throws -> [String] {
        try list(key).map {
            guard case .text(let text) = $0 else { throw VectorProblem("\(key) has a value that is not a text") }
            return text
        }
    }

    func object(_ key: String) throws -> [String: VectorValue] {
        guard case .object(let object) = try value(key) else { throw VectorProblem("\(key) is not an object") }
        return object
    }
}
