import SwiftUI

/// The second step of the sign-in.
struct TwoStepScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Two-step sign-in"), symbol: "lock.shield",
            "Here you will protect your account with a second step.",
            capability: "account.two-step"
        )
    }
}
