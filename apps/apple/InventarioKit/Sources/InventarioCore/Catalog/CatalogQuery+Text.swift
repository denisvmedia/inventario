import Foundation

extension CatalogQuery {
    /// The parameters of the server.
    enum Name {
        static let search = "q"
        static let area = "area_id"
        static let location = "location_id"
        static let unassigned = "unassigned"
        static let type = "type"
        static let status = "status"
        static let warranty = "warranty_status"
        static let seller = "seller_id"
        static let tags = "tags"
        static let tagMode = "tag_mode"
        static let excludedTags = "tags_exclude"
        static let lent = "lent_out"
        static let inactive = "include_inactive"
        static let sort = "sort"
        /// Which part of the list an answer has. It is no part of a query.
        static let pages = ["page", "per_page"]

        /// The ones with one value of any kind.
        static let single = [search, area, location, type, status, warranty, seller, tags, sort]
    }

    /// The statuses of the archive.
    static let gone = ItemStatus.allCases.filter { $0 != .inUse }.map(\.rawValue)

    /// What is sent to the server, in one order.
    public var parameters: [Condition] {
        let own = controls
        let order = own.last?.name == Name.sort ? 1 : 0
        return own.dropLast(order) + other + own.suffix(order)
    }

    /// The conditions that the app has a control for.
    var controls: [Condition] {
        var result: [Condition] = []
        func put(_ name: String, _ value: String) {
            if !value.isBlank { result.append(Condition(name, value)) }
        }
        func put(_ name: String, _ isSet: Bool, as value: String = "true") {
            if isSet { result.append(Condition(name, value)) }
        }
        put(Name.search, search.trimmingCharacters(in: .whitespacesAndNewlines))
        put(Name.area, area)
        put(Name.location, location)
        put(Name.unassigned, isUnassigned)
        put(Name.type, type)
        for status in statuses { put(Name.status, status) }
        put(Name.warranty, warranty)
        put(Name.seller, seller)
        put(Name.tags, tags.joined(separator: ","))
        put(Name.lent, isLent)
        put(Name.inactive, isActiveOnly, as: "false")
        for gap in missing.map(\.rawValue).sorted() { put(gap, true) }
        put(Name.sort, sort)
        return result
    }

    private var statuses: [String] {
        isArchive && status.isEmpty && !other.contains { $0.name == Name.status } ? Self.gone : [status]
    }

    /// The query as a saved view keeps it.
    public var text: String {
        parameters.map { "\(Self.encoded($0.name))=\(Self.encoded($0.value))" }.joined(separator: "&")
    }

    /// Reads the query of a saved view or of an address of the web app.
    public init(text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pairs = (text.hasPrefix("?") ? text.dropFirst() : text[...]).split(separator: "&").map { part in
            let sides = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return Condition(Self.decoded(sides[0]), sides.count > 1 ? Self.decoded(sides[1]) : "")
        }
        .filter { !Name.pages.contains($0.name) && !$0.value.isBlank }
        let values = Dictionary(grouping: pairs, by: \.name).mapValues { $0.map(\.value) }
        // A condition with several values has no control here, so all of it is kept as it is.
        func one(_ name: String) -> String { values[name].flatMap { $0.count == 1 ? $0[0] : nil } ?? "" }
        func isSet(_ name: String) -> Bool { one(name) == "true" }

        search = one(Name.search)
        area = one(Name.area)
        location = one(Name.location)
        isUnassigned = isSet(Name.unassigned)
        type = one(Name.type)
        status = one(Name.status)
        warranty = one(Name.warranty)
        seller = one(Name.seller)
        tags = one(Name.tags).split(separator: ",").map(String.init).filter { !$0.isBlank }
        isLent = isSet(Name.lent)
        missing = Set(ItemGap.allCases.filter { isSet($0.rawValue) })
        isActiveOnly = one(Name.inactive) == "false"
        let statuses = values[Name.status] ?? []
        isArchive = statuses.count == Self.gone.count && Set(statuses) == Set(Self.gone)
        sort = one(Name.sort)
        other = pairs.filter { pair in
            if pair.name == Name.status, isArchive { return false }
            return values[pair.name]?.count != 1 || !Self.hasControl(pair)
        }
    }

    private static func hasControl(_ pair: Condition) -> Bool {
        switch pair.name {
        case Name.unassigned, Name.lent: pair.value == "true"
        case Name.inactive: pair.value == "false"
        case let name where Name.single.contains(name): true
        case let name: ItemGap(rawValue: name) != nil && pair.value == "true"
        }
    }

    private static let plain = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*"
    )

    /// A form writes a space as a plus sign.
    private static func encoded(_ text: String) -> String {
        text.split(separator: " ", omittingEmptySubsequences: false)
            .map { $0.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }.joined(separator: "+")
    }

    private static func decoded(_ text: Substring) -> String {
        let text = text.replacing("+", with: " ")
        return text.removingPercentEncoding ?? String(text)
    }
}
