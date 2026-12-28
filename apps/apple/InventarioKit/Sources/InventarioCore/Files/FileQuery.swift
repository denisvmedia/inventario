import Foundation

/// What the list of all files shows.
public struct FileQuery: Sendable, Hashable, Codable {
    /// A part of the title of a file, or of the name of an item or a place that has it. A server up to version 0.10.0
    /// looks at the titles only.
    public var search = ""
    /// Nil for all kinds.
    public var kind: FileKind?
    /// The slugs of tags. A file has to have all of them.
    public var tags: Set<String> = []

    /// All files.
    public init() {}

    /// All files with one change.
    public init(_ change: (inout FileQuery) -> Void) {
        change(&self)
    }

    /// How many filters are set. The search is none.
    public var filterCount: Int { (kind == nil ? 0 : 1) + (tags.isEmpty ? 0 : 1) }

    public var withoutFilters: FileQuery { FileQuery { $0.search = search } }

    var parameters: [URLQueryItem] {
        var parameters: [URLQueryItem] = []
        if !search.isBlank { parameters.append(URLQueryItem(name: "search", value: search.trimmed)) }
        if let kind { parameters.append(URLQueryItem(name: "category", value: kind.rawValue)) }
        // In one order, so that the same question looks the same.
        if !tags.isEmpty { parameters.append(URLQueryItem(name: "tags", value: tags.sorted().joined(separator: ","))) }
        return parameters
    }
}
