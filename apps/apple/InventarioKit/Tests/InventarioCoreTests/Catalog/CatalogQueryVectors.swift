import InventarioCore

final class CatalogQueryVectors: VectorRunner {
    override static var file: String { "catalog-query.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        if vector.rule == "read" { return CatalogQuery(text: try vector.text("text")).vector }
        let query = try vector.query("query")
        switch vector.rule {
        case "round trip": return CatalogQuery(text: query.text).vector
        case "parameters": return .list(query.parameters.map(\.vector))
        case "filters": return .number(.init(query.filterCount))
        case "archive": return query.archive?.vector ?? .null
        case "subject": return .flag(query.isSubject)
        case "page": return page(of: query)
        case "tagged": return query.tagged(try vector.texts("tags")).vector
        case "lacking": return query.lacking(try vector.gaps("missing")).vector
        default: return try answer(vector, query: query, start: try vector.query("start"))
        }
    }

    private static func page(of query: CatalogQuery) -> VectorValue {
        switch query.spot {
        case .area(let id): VectorValue(["area", id])
        case .location(let id): VectorValue(["location", id])
        case nil: .null
        }
    }

    private static func answer(
        _ vector: VectorCase, query: CatalogQuery, start: CatalogQuery
    ) throws -> VectorValue {
        switch vector.rule {
        case "narrows": .flag(query.narrows(start))
        case "cleared": query.withoutFilters(start).vector
        case "within": query.within(start).vector
        case "fits": .flag(query.fits(start))
        default: throw vector.unknownRule
        }
    }
}

extension VectorInput {
    fileprivate func gaps(_ name: String) throws -> Set<ItemGap> {
        Set(try texts(name).map { text in
            guard let gap = ItemGap(rawValue: text) else { throw VectorProblem("there is no gap \(text)") }
            return gap
        })
    }

    /// A query as the text of a saved view, or as an object with what differs from the usual list.
    fileprivate func query(_ name: String) throws -> CatalogQuery {
        if case .text(let text) = try value(name) { return CatalogQuery(text: text) }
        let part = try part(name)
        func text(_ name: String) throws -> String { part.has(name) ? try part.text(name) : "" }
        func flag(_ name: String, else usual: Bool = false) throws -> Bool {
            part.has(name) ? try part.flag(name) : usual
        }
        var query = CatalogQuery()
        query.search = try text("search")
        query.area = try text("area")
        query.location = try text("place")
        query.isUnassigned = try flag("unassigned")
        query.type = try text("type")
        query.status = try text("status")
        query.warranty = try text("warranty")
        query.seller = try text("seller")
        query.sort = try text("sort")
        query.isLent = try flag("lent")
        query.isActiveOnly = try flag("active", else: true)
        query.isArchive = try flag("archived")
        if part.has("tags") { query.tags = try part.texts("tags") }
        if part.has("missing") { query.missing = try part.gaps("missing") }
        if part.has("other") {
            query.other = try part.list("other").map { pair in
                guard case .list(let sides) = pair, sides.count == 2, case .text(let name) = sides[0],
                    case .text(let value) = sides[1]
                else { throw VectorProblem("a condition is no pair") }
                return CatalogQuery.Condition(name, value)
            }
        }
        return query
    }
}

extension CatalogQuery.Condition {
    fileprivate var vector: VectorValue { VectorValue([name, value]) }
}

extension CatalogQuery {
    /// What differs from the usual list.
    fileprivate var vector: VectorValue {
        var result: [String: VectorValue] = [:]
        let texts = [
            "search": search, "area": area, "place": location, "type": type, "status": status, "warranty": warranty,
            "seller": seller, "sort": sort
        ]
        for (name, text) in texts where !text.isEmpty { result[name] = .text(text) }
        for (name, flag) in ["unassigned": isUnassigned, "lent": isLent, "archived": isArchive] where flag {
            result[name] = .flag(true)
        }
        if !isActiveOnly { result["active"] = .flag(false) }
        if !tags.isEmpty { result["tags"] = VectorValue(tags) }
        let gaps = ItemGap.allCases.filter(missing.contains).map(\.rawValue)
        if !gaps.isEmpty { result["missing"] = VectorValue(gaps) }
        if !other.isEmpty { result["other"] = .list(other.map(\.vector)) }
        return .object(result)
    }
}
