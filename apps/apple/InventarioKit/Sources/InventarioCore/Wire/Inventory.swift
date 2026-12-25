/// An inventory. The server calls it a group, but SwiftUI has a type of that name.
public struct Inventory: Sendable, Hashable, Codable, Identifiable {
    public let id: String
    /// The short name in the addresses of the server.
    public let slug: String
    public let name: String
    public let icon: String
    public let description: String
    public let currency: String
    /// Nil for a role that this version does not know. Such a member only looks.
    public let role: Role?
    public let hiddenSections: Set<InventorySection>
    /// Whether the server is converting the prices to another currency.
    public let isMigrating: Bool

    public var canWrite: Bool { role?.canWrite ?? false }
    public var canManagePlaces: Bool { role?.canManagePlaces ?? false }
    public var isOwner: Bool { role?.isOwner ?? false }
}

/// A part of an inventory that its settings can hide.
public enum InventorySection: String, CaseIterable, Codable, Sendable {
    case warranties, maintenance, loans, upcoming
}

extension Inventory: WireModel {
    enum Field: String, CaseIterable {
        case slug, name, icon, description
        case currency = "group_currency"
        case role = "current_user_role"
        case hiddenSections = "hidden_sections"
        case migration = "currency_migration_id"
    }

    static let schemas = [WireSchema("models.LocationGroup", Field.allCases)]

    init(_ row: JSONValue) throws(Failure) {
        let data = row["attributes"]
        id = try row.needed("id")
        slug = try data.needed(Field.slug)
        name = data[Field.name].text
        icon = data[Field.icon].text
        description = data[Field.description].text
        currency = data[Field.currency].text
        role = Role(rawValue: data[Field.role].text)
        hiddenSections = Set(data[Field.hiddenSections].texts.compactMap(InventorySection.init))
        isMigrating = !data[Field.migration].text.isBlank
    }
}
