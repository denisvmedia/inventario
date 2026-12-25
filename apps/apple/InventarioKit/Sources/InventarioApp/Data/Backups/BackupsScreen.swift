import SwiftUI

/// The backups of the inventory.
struct BackupsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Backups"), symbol: "externaldrive",
            "Here you will make a backup of the inventory.",
            capability: "backups.make"
        )
    }
}
