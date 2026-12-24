import InventarioCore

final class RoleVectors: VectorRunner {
    override static var file: String { "roles.json" }

    override static func answer(_ vector: VectorCase) throws -> VectorValue {
        if vector.rule == "invites" { return VectorValue(Role.invites.map(\.rawValue)) }
        let role = Role(rawValue: try vector.text("role"))
        switch vector.rule {
        case "rights":
            return .object([
                "changeItems": .flag(role?.canWrite ?? false), "managePlaces": .flag(role?.canManagePlaces ?? false),
                "deleteInventory": .flag(role?.isOwner ?? false)
            ])
        case "gives":
            return VectorValue((role?.gives ?? []).map(\.rawValue))
        case "member":
            let member = Role(rawValue: try vector.text("member"))
            return .flag(try role?.canChange(member: member, own: vector.flag("own")) ?? false)
        default:
            throw vector.unknownRule
        }
    }
}
