import Foundation

public enum TrashKind: String, Sendable {
    case items = "commodities"
    case files

    fileprivate var list: APIOperation { self == .items ? TrashCalls.items : TrashCalls.files }

    fileprivate func operation(purge: Bool) -> APIOperation {
        switch self {
        case .items: purge ? TrashCalls.purgeItems : TrashCalls.restoreItems
        case .files: purge ? TrashCalls.purgeFiles : TrashCalls.restoreFiles
        }
    }
}

public struct TrashEntry: Sendable, Identifiable, WireModel {
    public let id: String
    public let name: String
    public let type: String
    public let isPhoto: Bool
    public let until: Date?

    static let schemas = [
        WireSchema("models.Commodity", names: ["name", "type"]),
        WireSchema("models.FileEntity", names: ["title", "path", "mime_type"]),
        WireSchema("jsonapi.TrashedCommodityMeta", names: ["expires_at"]),
        WireSchema("jsonapi.TrashEntryMeta", names: ["expires_at"]),
        WireSchema("jsonapi.TrashListMeta", names: ["total_pages", "total"]),
        WireSchema("jsonapi.BulkResultAttrs", names: ["succeeded", "failed"]),
        WireSchema("jsonapi.TrashBulkRestoreAttrs", names: ["succeeded", "failed"]),
        WireSchema("jsonapi.BulkResultFail", names: ["name", "id", "code"])
    ]

    init(_ row: JSONValue) throws(Failure) {
        id = try row.needed("id")
        let data = row["attributes"]
        name = ["name", "title", "path"].map { data[$0].text }.first { !$0.isBlank } ?? id
        type = data["type"].text
        isPhoto = data["mime_type"].text.hasPrefix("image/")
        until = row["meta"]["expires_at"].moment
    }
}

public struct TrashResult: Sendable {
    public struct Refusal: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let code: String
    }

    public fileprivate(set) var changed: [String] = []
    public fileprivate(set) var failed: [Refusal] = []
    /// A later chunk failed after the server had answered at least one.
    public fileprivate(set) var interruption: Failure?
}

extension Connection {
    public func trash(_ kind: TrashKind, in inventory: Inventory, page: Int) async throws -> Page<TrashEntry> {
        guard inventory.canWrite else { throw Failure.forbidden }
        let answer = try await api(kind.list, inventory.slug, query: [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "per_page", value: String(PageSize.records))
        ])
        return try Page(
            entries: answer.rows().map(TrashEntry.init),
            hasMore: page < (answer["meta"]["total_pages"].int ?? 0), total: answer["meta"]["total"].int
        )
    }

    public func emptyTrash(in inventory: Inventory) async throws {
        guard inventory.canManagePlaces else { throw Failure.forbidden }
        _ = try await api(TrashCalls.empty, inventory.slug)
    }

    public func changeTrash(
        _ kind: TrashKind, in inventory: Inventory, ids: [String], purge: Bool
    ) async throws -> TrashResult {
        guard purge ? inventory.canManagePlaces : inventory.canWrite else { throw Failure.forbidden }
        let start = try current()
        var result = TrashResult()
        for index in stride(from: 0, to: ids.count, by: ChangeLimit.records) {
            do {
                try Task.checkCancellation()
                try latest(of: start)
                let chunk = Array(ids[index...].prefix(ChangeLimit.records))
                let body: JSONValue = ["data": ["type": .text(kind.rawValue), "attributes": ["ids": JSONValue(chunk)]]]
                let answer = try await api(kind.operation(purge: purge), inventory.slug, body: body)
                let data = answer["data"]["attributes"]
                let changed = data["succeeded"].texts
                let failed = try data["failed"].list.map { row in
                    let id = try row.needed("id")
                    let name = row["name"].text
                    return TrashResult.Refusal(id: id, name: name.isBlank ? id : name, code: row["code"].text)
                }
                guard Set(changed + failed.map(\.id)) == Set(chunk) else { throw Failure.unexpected }
                result.changed += changed
                result.failed += failed
            } catch let failure as Failure where index > 0 {
                result.interruption = failure
                break
            }
        }
        return result
    }
}
