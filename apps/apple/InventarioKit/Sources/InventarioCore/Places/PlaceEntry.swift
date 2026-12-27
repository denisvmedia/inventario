/// What a person enters for a location. The server takes the whole record with every change.
public struct LocationEntry: Sendable, Hashable {
    public static let longestName = 200
    public static let longestDescription = 200
    public static let longestAddress = 2000

    /// The pictures to choose from. Another app can have set one that is not among them.
    public static let icons = ["🏠", "🏡", "🏢", "🏗️", "🏚️", "🚗", "🌿", "🌊", "⛺", "🏕️", "🔑", "📦"]

    public var name = "" {
        didSet { name = name.cut(to: Self.longestName) }
    }
    /// One line. A line break becomes a space.
    public var description = "" {
        didSet { description = description.replacing(/\R/, with: " ").cut(to: Self.longestDescription) }
    }
    public var address = "" {
        didSet { address = address.cut(to: Self.longestAddress) }
    }
    /// Blank for none.
    public var icon = ""

    public init() {}

    public init(_ location: Location) {
        name = location.name
        description = location.description
        address = location.address
        icon = location.icon
    }

    /// Whether the server takes it.
    public var isComplete: Bool { !name.isBlank }

    var fields: JSONValue {
        [
            "name": .text(name.trimmed), "description": .text(description.trimmed), "address": .text(address.trimmed),
            "icon": .text(icon)
        ]
    }
}

/// What a person enters for an area.
public struct AreaEntry: Sendable, Hashable {
    public static let longestName = LocationEntry.longestName

    /// As in `LocationEntry`.
    public static let icons = [
        "🍳", "🛋️", "💼", "🧺", "🪣", "🛏️", "🚿", "🎮", "📚", "🔧", "🪴", "🍷", "🎨", "🏋️", "🧹", "📦", "🚗", "🌿", "🔑", "⚡"
    ]

    public var name = "" {
        didSet { name = name.cut(to: Self.longestName) }
    }
    /// The location that it is in. Blank until the person has chosen one.
    public var location: Location.ID
    /// Blank for none.
    public var icon = ""

    public init(in location: Location.ID = "") {
        self.location = location
    }

    public init(_ area: Area) {
        name = area.name
        location = area.location
        icon = area.icon
    }

    /// Whether the server takes it.
    public var isComplete: Bool { !name.isBlank && !location.isEmpty }

    var fields: JSONValue {
        ["name": .text(name.trimmed), "location_id": .text(location), "icon": .text(icon)]
    }
}
