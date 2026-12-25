import SwiftUI

/// The change of the currency of the inventory.
struct CurrencyScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Currency"), symbol: "eurosign.arrow.circlepath",
            "Here you will change the currency of the inventory and see the new totals first.",
            capability: "currency.change"
        )
    }
}
