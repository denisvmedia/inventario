import Foundation

/// On the device, a value of the server is kept as the text that it came with, so that it still has each of its digits
/// after a restart.
extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        self = try JSONValue(json: Data(try decoder.singleValueContainer().decode(String.self).utf8))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(bytes: json, encoding: .utf8))
    }
}

extension JSONObject: Codable {
    public init(from decoder: any Decoder) throws {
        self = try JSONValue(from: decoder).object
    }

    public func encode(to encoder: any Encoder) throws {
        try JSONValue.object(self).encode(to: encoder)
    }
}
