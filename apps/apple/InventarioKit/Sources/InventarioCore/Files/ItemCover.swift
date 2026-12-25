/// How large a picture is shown.
public enum CoverSize: String, CaseIterable, Sendable {
    /// In a row of a list.
    case row
    /// On a tile or a card.
    case tile
    /// Across a page.
    case detail

    /// The longer side of the picture, in pixels.
    public var pixels: Int {
        switch self {
        case .row: 180
        case .tile: 360
        case .detail: 680
        }
    }
}

/// The links to the small pictures that the server has made of a photo. Whoever knows such a link may see the picture.
public struct Thumbnails: Sendable, Hashable, Confidential {
    let small: String?
    let medium: String?
    let large: String?

    /// The server makes them of JPEG and PNG files only.
    public var isEmpty: Bool { small == nil && medium == nil && large == nil }

    /// The link to the picture for this size, or to the closest one that there is.
    func link(for size: CoverSize) -> String? {
        switch size {
        case .row: small ?? medium ?? large
        case .tile: medium ?? large ?? small
        case .detail: large ?? medium ?? small
        }
    }
}

/// What the app needs to show the picture of a file in a list. The cover of an item is one, and so is the preview of an
/// `Attachment`.
public struct ItemCover: Sendable, Hashable {
    public let fileID: String
    /// Nil when only the server knows whether there are any.
    let thumbnails: Thumbnails?
}

/// The links to a file.
public struct FileLinks: Sendable, Hashable, Confidential {
    /// Nil when the app has to ask for it.
    let original: String?
    let thumbnails: Thumbnails
}

// MARK: - Reading

extension Thumbnails {
    enum Field: String, CaseIterable {
        case small, medium, large
    }

    init(_ data: JSONValue) {
        small = data[Field.small].filled
        medium = data[Field.medium].filled
        large = data[Field.large].filled
    }
}

extension ItemCover: WireModel {
    enum Field: String, CaseIterable {
        case fileID = "file_id"
        case thumbnails
    }

    static let schemas = [WireSchema("jsonapi.CommodityCover", Field.allCases)]

    /// Nil for an item without a photo that the server can show.
    init?(_ data: JSONValue) {
        let thumbnails = Thumbnails(data[Field.thumbnails])
        guard let fileID = data[Field.fileID].filled, !thumbnails.isEmpty else { return nil }
        self.init(fileID: fileID, thumbnails: thumbnails)
    }
}

extension FileLinks: WireModel {
    enum Field: String, CaseIterable {
        case original = "url"
        case thumbnails
    }

    static let schemas = [WireSchema("jsonapi.URLData", Field.allCases)]

    init(_ data: JSONValue) {
        original = data[Field.original].filled
        thumbnails = Thumbnails(data[Field.thumbnails])
    }

    /// The links to one file in an answer about files. Nil when it has none for this file.
    static func of(_ fileID: String, in answer: JSONValue) -> FileLinks? {
        let links = answer["meta"]["signed_urls"][fileID]
        return links.isNull ? nil : FileLinks(links)
    }
}

extension JSONValue {
    /// The text, when there is something in it.
    fileprivate var filled: String? { text.isBlank ? nil : text }
}
