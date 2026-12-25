import SwiftUI

/// The tokens for other programs.
struct AccessTokensScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Access tokens"), symbol: "key",
            "Here you will create and delete tokens for other programs.",
            capability: "account.api-tokens"
        )
    }
}
