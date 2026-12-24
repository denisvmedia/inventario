import Foundation

extension JSONValue {
    /// Reads one value. Throws `Failure.unexpected` when `data` is anything but JSON.
    public init(json data: Data) throws(Failure) {
        guard String(validating: data, as: UTF8.self) != nil else { throw .unexpected }
        var reader = JSONReader(bytes: Array(data))
        self = try reader.document()
    }

    /// The value as compact JSON.
    public var json: Data {
        var bytes: [UInt8] = []
        write(to: &bytes)
        return Data(bytes)
    }

    private func write(to bytes: inout [UInt8]) {
        switch self {
        case .null: bytes += "null".utf8
        case .flag(let flag): bytes += (flag ? "true" : "false").utf8
        case .number(let number): bytes += number.literal.utf8
        case .text(let text): Self.write(text, to: &bytes)
        case .list(let list):
            bytes.append(.openingList)
            for (index, value) in list.enumerated() {
                if index > 0 { bytes.append(.comma) }
                value.write(to: &bytes)
            }
            bytes.append(.closingList)
        case .object(let object):
            bytes.append(.openingObject)
            object.forEach { name, value in
                if bytes.last != .openingObject { bytes.append(.comma) }
                Self.write(name, to: &bytes)
                bytes.append(.colon)
                value.write(to: &bytes)
            }
            bytes.append(.closingObject)
        }
    }

    /// Escapes what the encoder of the server escapes, so that a text it sent goes back byte for byte.
    private static func write(_ text: String, to bytes: inout [UInt8]) {
        bytes.append(.quote)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"", "\\": bytes += "\\\(scalar)".utf8
            case "\u{8}": bytes += "\\b".utf8
            case "\u{C}": bytes += "\\f".utf8
            case "\n": bytes += "\\n".utf8
            case "\r": bytes += "\\r".utf8
            case "\t": bytes += "\\t".utf8
            case ..<" ", "<", ">", "&", "\u{2028}", "\u{2029}":
                bytes += String(format: "\\u%04x", scalar.value).utf8
            default: bytes += String(scalar).utf8
            }
        }
        bytes.append(.quote)
    }
}

extension UInt8 {
    fileprivate static let quote = UInt8(ascii: "\"")
    fileprivate static let backslash = UInt8(ascii: "\\")
    fileprivate static let comma = UInt8(ascii: ",")
    fileprivate static let colon = UInt8(ascii: ":")
    fileprivate static let openingList = UInt8(ascii: "[")
    fileprivate static let closingList = UInt8(ascii: "]")
    fileprivate static let openingObject = UInt8(ascii: "{")
    fileprivate static let closingObject = UInt8(ascii: "}")

    fileprivate var isDigit: Bool { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(self) }
}

/// Reads JSON as RFC 8259 defines it. `JSONDecoder` turns numbers into `Decimal` or `Double` and forgets how they
/// were written, and the order of the fields.
private struct JSONReader {
    /// An answer of the server has a few levels. The limit keeps a hostile one from exhausting the stack.
    static let deepest = 100

    let bytes: [UInt8]
    private var position = 0
    private var depth = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    private var next: UInt8? { position < bytes.count ? bytes[position] : nil }

    mutating func document() throws(Failure) -> JSONValue {
        let value = try value()
        skipSpace()
        guard next == nil else { throw .unexpected }
        return value
    }

    private mutating func value() throws(Failure) -> JSONValue {
        skipSpace()
        switch next {
        case .openingObject: return try nested { reader throws(Failure) in try reader.object() }
        case .openingList: return try nested { reader throws(Failure) in try reader.list() }
        case .quote: return .text(try text())
        case UInt8(ascii: "t"): return try word("true", means: true)
        case UInt8(ascii: "f"): return try word("false", means: false)
        case UInt8(ascii: "n"): return try word("null", means: .null)
        default: return .number(try number())
        }
    }

    private mutating func nested(
        _ read: (inout JSONReader) throws(Failure) -> JSONValue
    ) throws(Failure) -> JSONValue {
        guard depth < Self.deepest else { throw .unexpected }
        depth += 1
        position += 1
        let value = try read(&self)
        depth -= 1
        return value
    }

    private mutating func object() throws(Failure) -> JSONValue {
        var object = JSONObject()
        skipSpace()
        if take(.closingObject) { return .object(object) }
        repeat {
            skipSpace()
            guard next == .quote else { throw .unexpected }
            let name = try text()
            skipSpace()
            guard take(.colon) else { throw .unexpected }
            object[name] = try value()
            skipSpace()
        } while take(.comma)
        guard take(.closingObject) else { throw .unexpected }
        return .object(object)
    }

    private mutating func list() throws(Failure) -> JSONValue {
        var list: [JSONValue] = []
        skipSpace()
        if take(.closingList) { return .list(list) }
        repeat {
            list.append(try value())
            skipSpace()
        } while take(.comma)
        guard take(.closingList) else { throw .unexpected }
        return .list(list)
    }

    private mutating func number() throws(Failure) -> JSONNumber {
        let start = position
        _ = take(UInt8(ascii: "-"))
        if !take(UInt8(ascii: "0")) { try digits() }
        if take(UInt8(ascii: ".")) { try digits() }
        if take(UInt8(ascii: "e")) || take(UInt8(ascii: "E")) {
            if !take(UInt8(ascii: "+")) { _ = take(UInt8(ascii: "-")) }
            try digits()
        }
        return JSONNumber(literal: try string(bytes[start..<position]))
    }

    private mutating func digits() throws(Failure) {
        guard next?.isDigit == true else { throw .unexpected }
        while next?.isDigit == true { position += 1 }
    }

    private mutating func text() throws(Failure) -> String {
        position += 1
        var content: [UInt8] = []
        var start = position
        while let byte = next {
            switch byte {
            case .quote:
                content += bytes[start..<position]
                position += 1
                return try string(content[...])
            case .backslash:
                content += bytes[start..<position]
                position += 1
                content += String(try escaped()).utf8
                start = position
            case ..<0x20:
                throw .unexpected
            default:
                position += 1
            }
        }
        throw .unexpected
    }

    private func string(_ bytes: ArraySlice<UInt8>) throws(Failure) -> String {
        guard let text = String(validating: bytes, as: UTF8.self) else { throw .unexpected }
        return text
    }

    private mutating func escaped() throws(Failure) -> Unicode.Scalar {
        guard let byte = next else { throw .unexpected }
        position += 1
        switch byte {
        case .quote, .backslash, UInt8(ascii: "/"): return Unicode.Scalar(byte)
        case UInt8(ascii: "b"): return "\u{8}"
        case UInt8(ascii: "f"): return "\u{C}"
        case UInt8(ascii: "n"): return "\n"
        case UInt8(ascii: "r"): return "\r"
        case UInt8(ascii: "t"): return "\t"
        case UInt8(ascii: "u"): return try scalar()
        default: throw .unexpected
        }
    }

    /// Half of a surrogate pair becomes the replacement character, as it does in Go.
    private mutating func scalar() throws(Failure) -> Unicode.Scalar {
        let first = try unit()
        if let scalar = Unicode.Scalar(first) { return scalar }
        let start = position
        if UTF16.isLeadSurrogate(UInt16(first)), take(.backslash), take(UInt8(ascii: "u")) {
            let second = try unit()
            if UTF16.isTrailSurrogate(UInt16(second)),
                let scalar = Unicode.Scalar(0x10000 + (first - 0xD800) << 10 + (second - 0xDC00)) {
                return scalar
            }
        }
        position = start
        return "\u{FFFD}"
    }

    private mutating func unit() throws(Failure) -> UInt32 {
        guard position + 4 <= bytes.count else { throw .unexpected }
        let digits = try string(bytes[position..<position + 4])
        guard digits.allSatisfy(\.isHexDigit), let unit = UInt32(digits, radix: 16) else { throw .unexpected }
        position += 4
        return unit
    }

    private mutating func word(_ word: String, means value: JSONValue) throws(Failure) -> JSONValue {
        guard bytes[position...].starts(with: word.utf8) else { throw .unexpected }
        position += word.utf8.count
        return value
    }

    private mutating func take(_ byte: UInt8) -> Bool {
        guard next == byte else { return false }
        position += 1
        return true
    }

    private mutating func skipSpace() {
        while let byte = next, [0x20, 0x09, 0x0A, 0x0D].contains(byte) { position += 1 }
    }
}
