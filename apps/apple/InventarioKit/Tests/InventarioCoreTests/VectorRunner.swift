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

    /// The lists of the app that need a case for each value, by the name that the value has in the input.
    class var every: [String: [String]] { [:] }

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

/// Values with names that belong to the vectors. It remembers which of them the runner has used, so that a misspelled
/// name is noticed. That goes for the objects inside, too, when the runner takes them with `part` and `parts`.
class VectorInput {
    private let values: [String: VectorValue]
    private var used: Set<String> = []
    private var inside: [String: VectorInput] = [:]

    init(_ values: [String: VectorValue]) {
        self.values = values
    }

    var unused: [String] {
        Set(values.keys).subtracting(used).sorted()
            + inside.sorted { $0.key < $1.key }.flatMap { name, part in part.unused.map { "\(name).\($0)" } }
    }

    func has(_ name: String) -> Bool { values[name] != nil }

    /// The text of this name when there is one. It does not count as used.
    func given(_ name: String) -> String? {
        guard case .text(let text) = values[name] else { return nil }
        return text
    }

    func text(_ name: String) throws -> String {
        guard case .text(let text) = try value(name) else { throw VectorProblem("\(name) is not a text") }
        return text
    }

    func textOrNil(_ name: String) throws -> String? {
        try value(name) == .null ? nil : text(name)
    }

    func number(_ name: String) throws -> Decimal {
        guard case .number(let number) = try value(name) else { throw VectorProblem("\(name) is not a number") }
        return number
    }

    func flag(_ name: String) throws -> Bool {
        guard case .flag(let flag) = try value(name) else { throw VectorProblem("\(name) is not true or false") }
        return flag
    }

    func texts(_ name: String) throws -> [String] {
        try list(name).map {
            guard case .text(let text) = $0 else { throw VectorProblem("\(name) has a value that is not a text") }
            return text
        }
    }

    /// An object with names that belong to the vectors, such as a form.
    func part(_ name: String) throws -> VectorInput {
        try part(name, of: value(name))
    }

    func parts(_ name: String) throws -> [VectorInput] {
        try list(name).enumerated().map { try part("\(name)[\($0)]", of: $1) }
    }

    /// A value as it is, for data that is not the vectors' own: an answer of the server, or values by the id
    /// of a field.
    func value(_ name: String) throws -> VectorValue {
        guard let value = values[name] else { throw VectorProblem("the input has no \(name)") }
        used.insert(name)
        return value
    }

    func raw(_ name: String) throws -> [String: VectorValue] {
        guard case .object(let object) = try value(name) else { throw VectorProblem("\(name) is not an object") }
        return object
    }

    func list(_ name: String) throws -> [VectorValue] {
        guard case .list(let list) = try value(name) else { throw VectorProblem("\(name) is not a list") }
        return list
    }

    private func part(_ name: String, of value: VectorValue) throws -> VectorInput {
        if let part = inside[name] { return part }
        guard case .object(let object) = value else { throw VectorProblem("\(name) is not an object") }
        let part = VectorInput(object)
        inside[name] = part
        return part
    }
}

final class VectorCase: VectorInput {
    let name: String
    /// Which of the rules of its file the case is about.
    let rule: String

    init(name: String, rule: String, input: [String: VectorValue]) {
        self.name = name
        self.rule = rule
        super.init(input)
    }

    /// The error for a rule that the runner does not know.
    var unknownRule: VectorProblem { VectorProblem("there is no runner for the rule \"\(rule)\"") }
}
