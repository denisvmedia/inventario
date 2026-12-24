/// A part of a list.
public struct Page<Entry: Sendable>: Sendable {
    public let entries: [Entry]
    public let hasMore: Bool
    /// The number of entries in the whole list, when the server tells it.
    public let total: Int?

    public init(entries: [Entry], hasMore: Bool, total: Int? = nil) {
        self.entries = entries
        self.hasMore = hasMore
        self.total = total
    }
}

/// How many rows one request asks for.
public enum PageSize {
    /// A list that grows as it is scrolled.
    public static let scrolled = 30
    /// The records of a settings screen.
    public static let records = 50
    /// A list that is read to its end.
    public static let whole = 100
}

/// How many records one request changes. The server refuses more.
public enum ChangeLimit {
    public static let records = 100
}
