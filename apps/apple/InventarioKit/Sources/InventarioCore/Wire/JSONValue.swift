import Foundation

/// A value of JSON that goes back to the server as it came: a number keeps its digits, an object the order of its
/// fields.
///
/// An answer can carry a token, so the description of a value does not tell its content.
public enum JSONValue: Sendable {
    case null
    case flag(Bool)
    case number(JSONNumber)
    case text(String)
    case list([JSONValue])
    case object(JSONObject)
}

/// A number with the digits it was written with. `10.50` stays `10.50`.
public struct JSONNumber: Sendable, Equatable {
    let literal: String

    /// The caller has checked that this is a number of JSON.
    init(literal: String) {
        self.literal = literal
    }

    public init(_ value: Int) {
        literal = String(value)
    }

    /// Nil when the text is not a number of JSON.
    init?(text: String) {
        guard case .number(let number) = try? JSONValue(json: Data(text.utf8)) else { return nil }
        self = number
    }

    public var int: Int? { Int(literal) }
    public var decimal: Decimal? { Decimal(string: literal, locale: Locale(identifier: "en_US_POSIX")) }
}

/// The fields of an object in their order. Two names are the same when their scalars are, as they are for the server.
public struct JSONObject: Sendable {
    private var fields: [(name: String, value: JSONValue)] = []

    public init() {}

    public var names: [String] { fields.map(\.name) }
    public var count: Int { fields.count }

    /// Nil when there is no such field. Assigning nil removes the field; a field that exists keeps its place.
    public subscript(name: String) -> JSONValue? {
        get { index(of: name).map { fields[$0].value } }
        set {
            switch (index(of: name), newValue) {
            case (let index?, let value?): fields[index].value = value
            case (let index?, nil): fields.remove(at: index)
            case (nil, let value?): fields.append((name, value))
            case (nil, nil): break
            }
        }
    }

    private func index(of name: String) -> Int? {
        fields.firstIndex { $0.name.isSame(as: name) }
    }

    func forEach(_ body: (String, JSONValue) throws -> Void) rethrows {
        for field in fields { try body(field.name, field.value) }
    }

    func filter(_ isIncluded: (String, JSONValue) -> Bool) -> JSONObject {
        var result = self
        result.fields = fields.filter { isIncluded($0.name, $0.value) }
        return result
    }
}

extension String {
    /// Whether both have the same scalars. For `==` a letter with an accent equals the letter followed by the accent.
    fileprivate func isSame(as other: String) -> Bool {
        self == other && utf8.elementsEqual(other.utf8)
    }
}

extension JSONValue: Equatable {
    public static func == (left: JSONValue, right: JSONValue) -> Bool {
        switch (left, right) {
        case (.null, .null): true
        case (.flag(let left), .flag(let right)): left == right
        case (.number(let left), .number(let right)): left == right
        case (.text(let left), .text(let right)): left.isSame(as: right)
        case (.list(let left), .list(let right)): left == right
        case (.object(let left), .object(let right)): left == right
        default: false
        }
    }
}

extension JSONObject: Equatable {
    /// The order of the fields does not count.
    public static func == (left: JSONObject, right: JSONObject) -> Bool {
        left.count == right.count && left.fields.allSatisfy { right[$0.name] == $0.value }
    }
}

// MARK: - Literals

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByNilLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .text(value) }
    public init(booleanLiteral value: Bool) { self = .flag(value) }
    public init(integerLiteral value: Int) { self = .number(JSONNumber(value)) }
    public init(nilLiteral: ()) { self = .null }
    public init(arrayLiteral elements: JSONValue...) { self = .list(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        var object = JSONObject()
        for (name, value) in elements { object[name] = value }
        self = .object(object)
    }

    /// `null` for a blank text.
    init(orNull text: String) {
        self = text.isBlank ? .null : .text(text)
    }

    init(_ texts: [String]) {
        self = .list(texts.map(JSONValue.text))
    }
}

extension JSONObject: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        for (name, value) in elements { self[name] = value }
    }
}

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
}

// MARK: - Reading

/// The reading is lenient: a field that is missing, null or of another kind is blank, empty or false.
extension JSONValue {
    /// The field of an object, `null` when there is none.
    public subscript(name: String) -> JSONValue {
        if case .object(let object) = self { object[name] ?? .null } else { .null }
    }

    public var isNull: Bool { self == .null }

    /// A text, or a number or a flag as it is written. Everything else is blank.
    public var text: String {
        switch self {
        case .text(let text): text
        case .number(let number): number.literal
        case .flag(let flag): flag ? "true" : "false"
        case .null, .list, .object: ""
        }
    }

    public var int: Int? {
        switch self {
        case .number(let number): number.int
        case .text(let text): Int(text)
        case .null, .flag, .list, .object: nil
        }
    }

    public var flag: Bool? { if case .flag(let flag) = self { flag } else { nil } }
    public var list: [JSONValue] { if case .list(let list) = self { list } else { [] } }
    public var texts: [String] { list.map(\.text) }
    public var object: JSONObject { if case .object(let object) = self { object } else { [:] } }

    /// A text that an answer cannot do without.
    func needed(_ name: String) throws(Failure) -> String {
        let text = self[name].text
        guard !text.isEmpty else { throw .unexpected }
        return text
    }

    /// The entries of a list. The server writes an empty one as `null` too.
    public func rows() throws(Failure) -> [JSONValue] {
        guard case .object(let object) = self, let data = object["data"] else { throw .unexpected }
        switch data {
        case .null: return []
        case .list(let list): return list
        case .flag, .number, .text, .object: throw .unexpected
        }
    }
}

// MARK: - Descriptions

extension JSONValue: Confidential {}
extension JSONNumber: Confidential {}
extension JSONObject: Confidential {}
