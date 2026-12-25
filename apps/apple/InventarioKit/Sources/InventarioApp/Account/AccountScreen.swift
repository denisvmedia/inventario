import SwiftUI

/// The name of the person and the inventory that opens first.
struct AccountScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Account"), symbol: "person.crop.circle",
            "Here you will change your name, your photo and the inventory that opens first.",
            capability: "account.profile"
        )
    }
}
