import Foundation

@testable import InventarioCore

extension VectorValue {
    var json: JSONValue {
        switch self {
        case .null: .null
        case .flag(let flag): .flag(flag)
        case .number(let number): .number(JSONNumber(literal: "\(number)"))
        case .text(let text): .text(text)
        case .list(let list): .list(list.map(\.json))
        case .object(let object):
            .object(object.sorted { $0.key < $1.key }.reduce(into: JSONObject()) { $0[$1.key] = $1.value.json })
        }
    }

    init(_ json: JSONValue) throws {
        self = try JSONDecoder().decode(VectorValue.self, from: json.json)
    }

    init(_ texts: [String]) {
        self = .list(texts.map(VectorValue.text))
    }
}
