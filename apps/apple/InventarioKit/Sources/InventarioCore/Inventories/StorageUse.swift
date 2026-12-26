/// How much space the files of an inventory take on the server, in bytes.
public struct StorageUse: Sendable, Equatable {
    public enum Part: String, CaseIterable, Sendable {
        case photos = "images"
        case documents, other
        case backups = "exports"
        case trash
    }

    public let used: Int
    /// Nil when there is no limit.
    public let quota: Int?
    private let parts: [Part: Int]

    public init(used: Int, quota: Int?, parts: [Part: Int]) {
        self.used = used
        self.quota = quota.flatMap { $0 > 0 ? $0 : nil }
        self.parts = parts
    }

    public func bytes(of part: Part) -> Int { parts[part] ?? 0 }

    /// How full it is, from 0 to 1. Nil when there is no limit.
    public var share: Double? { quota.map { min(max(Double(used) / Double($0), 0), 1) } }
}

extension StorageUse: WireModel {
    enum Field: String {
        case used = "used_bytes"
        case quota = "quota_bytes"
        case parts = "breakdown"
    }

    static let schemas = [
        WireSchema("services.StorageUsage", [Field.used, .quota, .parts]),
        WireSchema("registry.StorageBreakdown", Part.allCases)
    ]

    init(_ data: JSONValue) {
        var parts: [Part: Int] = [:]
        for part in Part.allCases { parts[part] = data[Field.parts][part].int }
        self.init(used: data[Field.used].int ?? 0, quota: data[Field.quota].int, parts: parts)
    }
}

extension Connection {
    public func storageUse(of inventory: Inventory) async throws -> StorageUse {
        StorageUse(try await api(InventorySettings.storage, inventory.slug))
    }
}
