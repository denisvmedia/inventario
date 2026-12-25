import Foundation

/// A document in another system that an item points to. The server keeps its address only.
public struct LinkedDocument: Sendable, Hashable, Identifiable {
    public let id: String
    public let address: String
    /// The title, or the host of the address when there is none.
    public let title: String
    /// The name of the system that has the document. Blank when the server does not know it.
    public let source: String
}

extension LinkedDocument: WireModel {
    enum Field: String, CaseIterable {
        case url, title
        case source = "source_name"
    }

    static let schemas = [WireSchema("jsonapi.DocumentReferenceAttributes", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        address = data[Field.url].text
        let title = data[Field.title].text
        self.title = title.isBlank ? URL(string: address)?.host() ?? address : title
        source = data[Field.source].text
    }
}
