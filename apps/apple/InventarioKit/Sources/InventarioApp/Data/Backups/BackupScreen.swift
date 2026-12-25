import SwiftUI

/// One backup.
struct BackupScreen: View {
    init(_ workspace: Workspace, id: String) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Backup"), symbol: "externaldrive",
            "Here you will download a backup.",
            capability: "backups.download"
        )
    }
}
