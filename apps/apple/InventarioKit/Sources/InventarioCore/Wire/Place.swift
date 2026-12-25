/// The two levels of places.
public enum PlaceKind: String, CaseIterable, Codable, Sendable {
    case location, area
}

/// A place with areas in it, such as a house.
public struct Location: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let icon: String
    public let description: String
    public let address: String
}

/// A part of a location, such as a room. Items are in areas.
public struct Area: Sendable, Hashable, Identifiable {
    public let id: String
    public let location: Location.ID
    public let name: String
    public let icon: String
}

extension Location: WireModel {
    enum Field: String, CaseIterable {
        case name, icon, description, address
    }

    static let schemas = [WireSchema("models.Location", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        name = data[Field.name].text
        icon = data[Field.icon].text
        description = data[Field.description].text
        address = data[Field.address].text
    }
}

extension Area: WireModel {
    enum Field: String, CaseIterable {
        case name, icon
        case location = "location_id"
    }

    static let schemas = [WireSchema("models.Area", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        location = data[Field.location].text
        name = data[Field.name].text
        icon = data[Field.icon].text
    }
}
