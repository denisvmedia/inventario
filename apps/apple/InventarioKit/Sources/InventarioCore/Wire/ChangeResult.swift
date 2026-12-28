/// What became of a change to several records.
public struct ChangeResult: Sendable, Equatable {
    /// A record that stays as it was.
    public struct Refusal: Sendable, Equatable, Identifiable {
        public let id: String
        /// Blank when the server does not say it.
        public let name: String
        public let reason: Reason

        public init(id: String, name: String = "", reason: Reason = .refused) {
            self.id = id
            self.name = name
            self.reason = reason
        }
    }

    public enum Reason: Sendable, Equatable {
        /// It is in Trash or deleted.
        case missing
        case lent
        case refused
    }

    /// The records that are now as the person wants them, also those that were like that before.
    public var changed: [String]
    public var refused: [Refusal]
    /// Why the server did not get to the rest of the records.
    public var failure: Failure?

    public init(changed: [String] = [], refused: [Refusal] = [], failure: Failure? = nil) {
        self.changed = changed
        self.refused = refused
        self.failure = failure
    }
}

extension ChangeResult: WireModel {
    enum Field: String, CaseIterable {
        case succeeded, skipped, failed
    }

    enum RefusalField: String, CaseIterable {
        case id, name, code
    }

    static let schemas = [
        WireSchema("jsonapi.BulkResultAttrs", Field.allCases),
        WireSchema("jsonapi.BulkResultFail", RefusalField.allCases)
    ]

    init(_ data: JSONValue) {
        changed = data[Field.succeeded].texts + data[Field.skipped].list.map { $0[RefusalField.id].text }
        refused = data[Field.failed].list.map { row in
            let reason: Reason = switch row[RefusalField.code].text {
            case "not_found", "in_trash": .missing
            case "lent_out": .lent
            default: .refused
            }
            return Refusal(
                id: row[RefusalField.id].text, name: row[RefusalField.name].text,
                reason: reason
            )
        }
        failure = nil
    }
}

extension Connection {
    /// Changes the records `ids` of a `type`, a part of them with each request. A request that fails ends it, and the
    /// result has what was done before.
    func change(
        _ ids: [String], _ type: String, with operation: APIOperation, in inventory: Inventory,
        _ fields: JSONObject = [:]
    ) async -> ChangeResult {
        var result = ChangeResult()
        for start in stride(from: 0, to: ids.count, by: ChangeLimit.records) {
            var attributes = fields
            attributes["ids"] = JSONValue(Array(ids[start...].prefix(ChangeLimit.records)))
            do {
                let answer = try await api(
                    operation, inventory.slug, body: ["data": ["type": .text(type), "attributes": .object(attributes)]]
                )
                let part = ChangeResult(answer["data"]["attributes"])
                result.changed += part.changed
                result.refused += part.refused
            } catch {
                result.failure = error as? Failure ?? .unexpected
                break
            }
        }
        return result
    }
}
