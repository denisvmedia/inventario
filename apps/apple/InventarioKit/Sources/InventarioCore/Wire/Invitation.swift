/// An invitation to an inventory, as somebody sees it who has the link.
public struct Invitation: Sendable, Hashable {
    /// The name and the icon of the inventory.
    public let name: String
    public let icon: String
    public let isUsed: Bool
    public let isExpired: Bool

    /// Whether it still opens the inventory.
    public var isOpen: Bool { !isUsed && !isExpired }
}

extension Invitation: WireModel {
    enum Field: String, CaseIterable {
        case name = "group_name"
        case icon = "group_icon"
        case isUsed = "used"
        case isExpired = "expired"
    }

    static let schemas = [WireSchema("jsonapi.InviteInfoAttr", Field.allCases)]

    init(_ answer: JSONValue) {
        let data = answer["data"]["attributes"]
        name = data[Field.name].text
        icon = data[Field.icon].text
        isUsed = data[Field.isUsed].flag ?? false
        isExpired = data[Field.isExpired].flag ?? false
    }
}
