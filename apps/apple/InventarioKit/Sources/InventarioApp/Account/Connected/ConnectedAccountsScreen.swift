import SwiftUI

/// The accounts of other services that sign the person in.
struct ConnectedAccountsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Connected accounts"), symbol: "link",
            "Here you will connect accounts of other services, to sign in with them.",
            capability: "sso.connect"
        )
    }
}
