import SwiftUI

/// The sign-ins of the account.
struct SignInHistoryScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Sign-in history"), symbol: "clock",
            "Here you will see when somebody signed in to your account.",
            capability: "account.login-history"
        )
    }
}
