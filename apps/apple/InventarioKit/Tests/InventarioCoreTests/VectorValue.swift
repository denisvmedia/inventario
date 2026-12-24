import Foundation

/// A value of JSON. The order of a list counts, that of the names in an object does not, and 5 equals 5.0.
enum VectorValue: Sendable {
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

extension VectorValue: Equatable {
    static func == (left: VectorValue, right: VectorValue) -> Bool {
        switch (left, right) {
        case (.null, .null): true
        case (.flag(let left), .flag(let right)): left == right
        case (.number(let left), .number(let right)): left == right
        case (.text(let left), .text(let right)): left.hasSameCodePoints(as: right)
        case (.list(let left), .list(let right)): left == right
        case (.object(let left), .object(let right)):
            left.count == right.count && left.allSatisfy { name, value in right.value(named: name) == value }
        default: false
        }
    }
}

extension String {
    /// Swift takes "é" and "e" with an accent for the same text. The server and Kotlin do not.
    fileprivate func hasSameCodePoints(as other: String) -> Bool {
        unicodeScalars.elementsEqual(other.unicodeScalars)
    }
}

extension [String: VectorValue] {
    fileprivate func value(named name: String) -> VectorValue? {
        index(forKey: name).flatMap { self[$0].key.hasSameCodePoints(as: name) ? self[$0].value : nil }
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
            if self == actual { return nil }
            let look = description == actual.description ? ", which looks the same and has other code points" : ""
            return "\(place)expected \(self), got \(actual)\(look)"
        }
        for name in Set(expected.keys).union(found.keys).sorted() {
            guard let value = found.value(named: name) else { return "\(place)\(name) is missing" }
            guard let wanted = expected.value(named: name) else { return "\(place)\(name) is not expected" }
            if let difference = wanted.difference(to: value, at: "\(place)\(name): ") { return difference }
        }
        return nil
    }
}
