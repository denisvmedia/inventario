import SwiftUI

/// The emails of the server about the inventory.
struct NotificationsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Notifications"), symbol: "envelope.badge",
            "Here you will choose which emails the server sends about warranties, loans and maintenance.",
            capability: "notifications.email"
        )
    }
}
