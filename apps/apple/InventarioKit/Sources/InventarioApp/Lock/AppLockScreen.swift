import SwiftUI

/// The PIN of the app.
struct AppLockScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "App lock"), symbol: "lock",
            "Here you will protect the app with a PIN.",
            capability: "lock.pin"
        )
    }
}
