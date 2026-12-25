import SwiftUI

/// How much room the files of the inventory take.
struct StorageScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Storage"), symbol: "internaldrive",
            "Here you will see how much room photos, documents and backups take.",
            capability: "inventory.storage"
        )
    }
}
