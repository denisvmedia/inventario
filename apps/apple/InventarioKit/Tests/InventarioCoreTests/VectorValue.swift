import Foundation

/// A value of JSON. The order of a list counts, that of the keys of an object does not, and 5 equals 5.0.
enum VectorValue: Equatable, Sendable {
    case null
    case flag(Bool)
    case number(Decimal)
    case text(String)
    case list([VectorValue])
    case object([String: VectorValue])

    /// `null` for nil.
    init(_ text: String?) {
        self = text.map(VectorValue.text) ?? .null
    }
}

extension VectorValue: Decodable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let flag = try? container.decode(Bool.self) {
            self = .flag(flag)
        } else if let number = try? container.decode(Decimal.self) {
            self = .number(number)
        } else if let text = try? container.decode(String.self) {
            self = .text(text)
        } else if let list = try? container.decode([VectorValue].self) {
            self = .list(list)
        } else {
            self = .object(try container.decode([String: VectorValue].self))
        }
    }
}

extension VectorValue: CustomStringConvertible {
    var description: String {
        switch self {
        case .null: "null"
        case .flag(let flag): "\(flag)"
        case .number(let number): "\(number)"
        case .text(let text): text.debugDescription
        case .list(let list): "[\(list.map(\.description).joined(separator: ", "))]"
        case .object(let object):
            "{\(object.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", "))}"
        }
    }
}

extension VectorValue {
    /// Where `actual` is not the expected value, or nil.
    func difference(to actual: VectorValue, at place: String = "") -> String? {
        guard case .object(let expected) = self, case .object(let found) = actual else {
            return self == actual ? nil : "\(place)expected \(self), got \(actual)"
        }
        for key in Set(expected.keys).union(found.keys).sorted() {
            guard let value = found[key] else { return "\(place)\(key) is missing" }
            guard let wanted = expected[key] else { return "\(place)\(key) is not expected" }
            if let difference = wanted.difference(to: value, at: "\(place)\(key): ") { return difference }
        }
        return nil
    }
}
