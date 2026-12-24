/// A part of an answer that the app reads. It names the definition in `go/docs/swagger.json` and the fields that are
/// read from it, and the contract test compares them.
protocol WireModel {
    static var schemas: [WireSchema] { get }
}

struct WireSchema: Sendable {
    let name: String
    let fields: [String]

    init<Field: RawRepresentable<String>>(_ name: String, _ fields: [Field]) {
        self.name = name
        self.fields = fields.map(\.rawValue)
    }

    init(_ name: String, names: [String]) {
        self.name = name
        fields = names
    }
}

extension JSONValue {
    subscript(field: some RawRepresentable<String>) -> JSONValue { self[field.rawValue] }

    func needed(_ field: some RawRepresentable<String>) throws(Failure) -> String { try needed(field.rawValue) }
}
