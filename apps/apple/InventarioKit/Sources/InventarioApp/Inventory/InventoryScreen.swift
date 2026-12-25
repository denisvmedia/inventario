import SwiftUI

/// The name, the description and the picture of the inventory.
struct InventoryScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Inventory"), symbol: "pencil",
            "Here you will change the name, the description and the picture of the inventory.",
            capability: "inventory.edit"
        )
    }
}
