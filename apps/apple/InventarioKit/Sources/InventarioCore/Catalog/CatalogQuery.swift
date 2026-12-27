/// What a list of items shows. It is written and read as the query of the items endpoint, so a saved view keeps the
/// conditions that the app has no control for.
///
/// A list shows the items in use unless it asks for a status, for the archive (everything that is sold, lost or gone in
/// another way), or for all of them.
public struct CatalogQuery: Hashable, Sendable {
    /// A parameter that the app has no control for, as it came.
    public struct Condition: Hashable, Sendable {
        public let name: String
        public let value: String

        public init(_ name: String, _ value: String) {
            self.name = name
            self.value = value
        }
    }

    public var search = ""
    /// The id of an area.
    public var area = ""
    /// The id of a location.
    public var location = ""
    public var isUnassigned = false
    /// The slug of an item type.
    public var type = ""
    /// A text, because a saved view can have a status that this version does not know. So can the order and the
    /// warranty.
    public var status = ""
    public var warranty = ""
    public var seller = ""
    /// The slugs of tags.
    public var tags: [String] = []
    public var isLent = false
    public var missing: Set<ItemGap> = []
    /// Leaves the archive and the drafts out.
    public var isActiveOnly = true
    public var isArchive = false
    public var other: [Condition] = []
    public var sort = ""

    /// The usual list.
    public init() {}

    /// The usual list with one change.
    public init(_ change: (inout CatalogQuery) -> Void) {
        change(&self)
    }
}

extension CatalogQuery {
    /// How many filters are set. The search and the order are none.
    public var filterCount: Int {
        let single = [
            !area.isEmpty || isUnassigned || !location.isEmpty, !type.isEmpty, !status.isEmpty, !warranty.isEmpty,
            !seller.isEmpty, !tags.isEmpty, isLent, !isActiveOnly, isArchive
        ]
        return single.count { $0 } + missing.count + other.count
    }

    /// How many filters are set in a list that was opened for `start`. What `start` asks for is none of them.
    public func filterCount(beyond start: CatalogQuery) -> Int {
        var own = self
        if area == start.area { own.area = "" }
        if location == start.location { own.location = "" }
        if type == start.type { own.type = "" }
        if seller == start.seller { own.seller = "" }
        own.tags.removeAll(where: start.tags.contains)
        own.isArchive = isArchive && !start.isArchive
        return own.filterCount
    }

    /// Whether something narrows the list that was opened for `start`.
    public func narrows(_ start: CatalogQuery) -> Bool { subject != start.subject }

    /// The same query without the search and the order.
    public var subject: CatalogQuery {
        var result = self
        result.search = ""
        result.sort = ""
        return result
    }

    public func withoutFilters(_ start: CatalogQuery = CatalogQuery()) -> CatalogQuery {
        var result = start
        result.search = search
        result.sort = sort
        return result
    }

    /// Items with these tags. Such an item is not without tags, and none of its tags is left out.
    public func tagged(_ chosen: [String]) -> CatalogQuery {
        var result = self
        result.tags = chosen
        guard !chosen.isEmpty else { return result }
        result.missing.remove(.tags)
        result.other = other.filter { $0.name != Name.excludedTags }
            + excludedTags.filter { !chosen.contains($0) }.map { Condition(Name.excludedTags, $0) }
        return result
    }

    /// Items that lack everything in `gaps`. An item without tags has none to look for or to leave out.
    public func lacking(_ gaps: Set<ItemGap>) -> CatalogQuery {
        var result = self
        result.missing = gaps
        guard gaps.contains(.tags) else { return result }
        result.tags = []
        result.other = other.filter { $0.name != Name.excludedTags && $0.name != Name.tagMode }
        return result
    }
}

// MARK: - The list of one thing

extension CatalogQuery {
    /// The archive of what this query looks through, or nil when the query says itself which statuses it wants.
    public var archive: CatalogQuery? {
        guard status.isEmpty, !isArchive, isActiveOnly, values(of: Name.status).isEmpty else { return nil }
        var result = self
        result.isArchive = true
        return result
    }

    /// Whether it asks for one place, type, seller or tag, or for the archive of one or of everything, and nothing
    /// else.
    public var isSubject: Bool {
        let subjects = [area, location, type, seller, tags.count == 1 ? tags[0] : ""].count { !$0.isEmpty }
        guard subjects == 1 || subjects == 0 && isArchive else { return false }
        return !narrows(
            CatalogQuery {
                $0.area = area
                $0.location = location
                $0.type = type
                $0.seller = seller
                $0.tags = Array(tags.prefix(1))
                $0.isArchive = isArchive
            }
        )
    }

    public enum Spot: Hashable, Sendable {
        case area(String)
        case location(String)
    }

    /// The place whose page shows exactly this.
    public var spot: Spot? {
        if !area.isEmpty, self == CatalogQuery({ $0.area = area }) { return .area(area) }
        if !location.isEmpty, self == CatalogQuery({ $0.location = location }) { return .location(location) }
        return nil
    }

    /// The same query, still limited to what the list was opened for. A control that is set takes the place of what a
    /// saved view asks for in `other` under the same name. The server would show the items of both.
    public func within(_ start: CatalogQuery) -> CatalogQuery {
        var result = limited(to: start)
        let set = Set(result.controls.map(\.name))
        result.other.removeAll { set.contains($0.name) }
        return result
    }

    private func limited(to start: CatalogQuery) -> CatalogQuery {
        guard start != CatalogQuery() else { return self }
        var result = self
        if !start.area.isEmpty { result.area = start.area }
        if !start.location.isEmpty { result.location = start.location }
        if !start.type.isEmpty { result.type = start.type }
        if !start.seller.isEmpty { result.seller = start.seller }
        result.tags = start.tags + tags.filter { !start.tags.contains($0) }
        result.isUnassigned = isUnassigned && start.area.isEmpty && start.location.isEmpty
        result.isArchive = start.isArchive || isArchive
        // The tag of the list is a condition of its own, never one of several to choose from.
        if !start.tags.isEmpty, let index = other.firstIndex(of: Self.anyTag) { result.other.remove(at: index) }
        return result
    }

    /// Whether `within` keeps all of this. A list of one place, type or seller cannot show another one, a list of one
    /// tag can ask neither for any of several others nor for items without it, and an archive has no items in use.
    public func fits(_ start: CatalogQuery) -> Bool {
        let own = [
            (Name.area, start.area, area), (Name.location, start.location, location), (Name.type, start.type, type),
            (Name.seller, start.seller, seller)
        ]
        let keepsOwn = own.allSatisfy { name, own, asked in
            own.isEmpty || (values(of: name) + [asked]).allSatisfy { $0.isEmpty || $0 == own }
        }
        let statuses = values(of: Name.status) + [status]
        return keepsOwn && (!isUnassigned || start.area.isEmpty && start.location.isEmpty) && fitsTags(start)
            && (!start.isArchive || statuses.allSatisfy { $0.isEmpty || Self.gone.contains($0) })
    }

    private func fitsTags(_ start: CatalogQuery) -> Bool {
        guard !start.tags.isEmpty else { return true }
        return (tags.count < 2 || !other.contains(Self.anyTag)) && !missing.contains(.tags)
            && !start.tags.contains(where: excludedTags.contains)
    }

    private func values(of name: String) -> [String] { other.filter { $0.name == name }.map(\.value) }

    private var excludedTags: [String] {
        values(of: Name.excludedTags).flatMap { $0.split(separator: ",") }.map { $0.trimmed }.filter { !$0.isEmpty }
    }

    private static let anyTag = Condition(Name.tagMode, "any")
}

extension Substring {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
