import Foundation

/// A document in another system that an item points to. The server keeps its address only.
public struct LinkedDocument: Sendable, Hashable, Identifiable {
    public let id: String
    public let address: String
    /// The title, or the host when there is none.
    public let title: String
    /// Where the document is. Nil when `title` already says it.
    public let host: String?
}

extension LinkedDocument: WireModel {
    enum Field: String, CaseIterable {
        case url, title
    }

    static let schemas = [WireSchema("jsonapi.DocumentReferenceAttributes", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        address = data[Field.url].text
        let title = data[Field.title].text
        let host = URL(string: address)?.host() ?? address
        self.title = title.isBlank ? host : title
        self.host = title.isBlank ? nil : host
    }
}
