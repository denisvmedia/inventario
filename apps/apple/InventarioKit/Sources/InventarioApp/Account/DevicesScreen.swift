import SwiftUI

/// Where the account is signed in.
struct DevicesScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Devices"), symbol: "iphone",
            "Here you will see where you are signed in, and sign out there.",
            capability: "account.sessions"
        )
    }
}
