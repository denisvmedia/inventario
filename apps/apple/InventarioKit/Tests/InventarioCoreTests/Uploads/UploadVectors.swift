import Foundation

@testable import InventarioCore

final class UploadMatchVectors: VectorRunner {
    override static var file: String { "upload-match.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        let files = try vector.list("files").map { try ArrivedFile(JSONValue($0)) }
        guard let tried = Date(moment: try vector.text("tried")) else { throw VectorProblem("tried is no moment") }
        return VectorValue(
            ArrivedFile.copy(
                in: files, sha256: try vector.text("sha256"), tried: tried, taken: Set(try vector.texts("taken"))
            )
        )
    }
}

final class StagedNameVectors: VectorRunner {
    override static var file: String { "staged-names.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        VectorValue(
            FileName.staged(
                try vector.text("name"), isPhoto: try vector.flag("asPhoto"), photo: try vector.text("photo"),
                document: try vector.text("document")
            )
        )
    }
}

extension JSONValue {
    /// An answer of the server that is a part of a case.
    fileprivate init(_ value: VectorValue) {
        self = switch value {
        case .null: .null
        case .flag(let flag): .flag(flag)
        case .number(let number): JSONNumber(text: "\(number)").map(JSONValue.number) ?? .null
        case .text(let text): .text(text)
        case .list(let list): .list(list.map(JSONValue.init))
        case .object(let object):
            .object(object.reduce(into: JSONObject()) { $0[$1.key] = JSONValue($1.value) })
        }
    }
}
