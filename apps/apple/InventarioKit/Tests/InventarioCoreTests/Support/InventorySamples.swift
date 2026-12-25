@testable import InventarioCore

extension Inventory {
    /// Its name, slug and id are all `name`.
    static func sample(_ name: String, role: Role = .owner) -> Inventory {
        Inventory(
            id: name, slug: name, name: name, icon: "", description: "", currency: "EUR", role: role,
            hiddenSections: [], isMigrating: false
        )
    }
}
