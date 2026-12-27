import SwiftUI

/// The item types of the inventory.
struct ItemTypesScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Item types"), symbol: "square.grid.2x2",
            "Here you will add, rename and delete item types.",
            capability: "organize.item-types"
        )
    }
}
