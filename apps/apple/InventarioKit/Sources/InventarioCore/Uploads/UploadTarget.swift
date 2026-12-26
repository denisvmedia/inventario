/// Where a file goes on the server, and whose file it is.
public struct UploadTarget: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable {
        case commodity, area, location
    }

    /// The account that has added the file. It goes to nobody else.
    public let owner: DataOwner
    /// The slug of the inventory.
    public let inventory: String
    /// The id of the item or the place. Nil for a file that is attached to nothing.
    public let entity: String?
    /// What `entity` is.
    public let kind: Kind
    /// Whether it is a backup for the server to import.
    public let isBackup: Bool

    public init(
        owner: DataOwner, inventory: String, entity: String? = nil, kind: Kind = .commodity, isBackup: Bool = false
    ) {
        self.owner = owner
        self.inventory = inventory
        self.entity = entity
        self.kind = kind
        self.isBackup = isBackup
    }
}
