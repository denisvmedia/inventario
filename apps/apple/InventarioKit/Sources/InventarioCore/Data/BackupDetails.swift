import Foundation

/// A backup and a restore have different names for work in progress.
public enum BackupState: String, Sendable {
    case waiting = "pending"
    case preparing = "in_progress"
    case running
    case done = "completed"
    case failed

    public var isWorking: Bool { self == .waiting || self == .preparing || self == .running }
}

public struct Backup: Sendable, Identifiable, WireModel {
    public let id: String
    public let description: String
    public let time: Date?
    public let state: BackupState
    public let error: String
    public let bytes: Int
    public let name: String
    public let locations: Int
    public let areas: Int
    public let items: Int
    public let files: Int

    private enum Field: String, CaseIterable {
        case description, status
        case time = "created_date"
        case error = "error_message"
        case bytes = "file_size"
        case path = "file_path"
        case locations = "location_count"
        case areas = "area_count"
        case items = "commodity_count"
        case files = "file_count"
    }

    static let schemas = [
        WireSchema("models.Export", Field.allCases),
        WireSchema("jsonapi.URLData", names: ["url"]),
        WireSchema("jsonapi.UploadData", names: ["fileNames"])
    ]

    init(_ row: JSONValue) throws(Failure) {
        id = try row.needed("id")
        let data = row["attributes"]
        description = data[Field.description].text
        time = data[Field.time].moment
        state = BackupState(rawValue: data[Field.status].text) ?? .failed
        error = data[Field.error].text
        bytes = data[Field.bytes].int ?? 0
        let last = data[Field.path].text.components(separatedBy: "/").last ?? ""
        name = SavedName.of(title: last, id: "inventario.inb", extension: nil)
        locations = data[Field.locations].int ?? 0
        areas = data[Field.areas].int ?? 0
        items = data[Field.items].int ?? 0
        files = data[Field.files].int ?? 0
    }
}

public struct BackupRestore: Sendable, Identifiable, WireModel {
    public let id: String
    public let time: Date?
    public let state: BackupState
    public let error: String
    public let items: Int
    public let errors: Int
    public let trial: Bool

    private enum Field: String, CaseIterable {
        case status, options
        case time = "created_date"
        case error = "error_message"
        case items = "commodity_count"
        case errors = "error_count"
    }

    static let schemas = [
        WireSchema("models.RestoreOperation", Field.allCases),
        WireSchema("models.RestoreOptions", names: ["dry_run", "strategy"])
    ]

    init(_ row: JSONValue) throws(Failure) {
        id = try row.needed("id")
        let data = row["attributes"]
        time = data[Field.time].moment
        state = BackupState(rawValue: data[Field.status].text) ?? .failed
        error = data[Field.error].text
        items = data[Field.items].int ?? 0
        errors = data[Field.errors].int ?? 0
        trial = data[Field.options]["dry_run"].flag == true
    }
}

public struct BackupDetails: Sendable {
    public let backup: Backup
    public let history: [BackupRestore]

    public var restoring: Bool { history.contains { $0.state.isWorking } }
    public var isWorking: Bool { backup.state.isWorking || restoring }
}
