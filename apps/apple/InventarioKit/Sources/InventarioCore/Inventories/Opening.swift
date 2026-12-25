/// The inventories of an account as the device remembers them, so that the last one opens before the server answers.
public struct RememberedInventories: Sendable, Equatable, Codable {
    public var inventories: [Inventory]
    /// The one that was open last. Nil when the person has not opened one, or the open one is gone.
    public var last: Inventory.ID?

    public init(inventories: [Inventory] = [], last: Inventory.ID? = nil) {
        self.inventories = inventories
        self.last = last
    }
}

/// Which inventory the app opens by itself.
public enum Opening: Sendable, Equatable {
    case open(Inventory)
    /// The person chooses. There can be none to choose from.
    case choose
    /// Only the account's own default can decide, and nobody has asked the server for it yet.
    case askForDefault

    /// `preferred` is the default of the account: nil when it is not known, and nil inside when there is none.
    ///
    /// The default counts only as long as nothing was opened on this device. After that the last one counts, and when
    /// that is gone, the person is not taken to another one without a word.
    public init(_ inventories: [Inventory], last: Inventory.ID?, preferred: Inventory.ID??) {
        if inventories.count == 1 {
            self = .open(inventories[0])
        } else if let last {
            self = inventories.first { $0.id == last }.map(Self.open) ?? .choose
        } else if inventories.isEmpty {
            self = .choose
        } else if let preferred {
            self = inventories.first { $0.id == preferred }.map(Self.open) ?? .choose
        } else {
            self = .askForDefault
        }
    }
}
