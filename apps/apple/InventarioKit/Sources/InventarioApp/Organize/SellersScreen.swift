import SwiftUI

/// The sellers of the inventory.
struct SellersScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Sellers"), symbol: "storefront",
            "Here you will add, edit and delete sellers.",
            capability: "organize.sellers"
        )
    }
}
