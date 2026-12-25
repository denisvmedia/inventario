import SwiftUI

/// The root of the tab Inbox.
struct InboxScreen: View {
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        PlaceholderPage(
            Text(.Shell.inbox), symbol: "tray", "Here you will find drafts and items to review.",
            capability: "inbox.list"
        )
        .refreshable { workspace.reload() }
        .rootBar(.Shell.inbox)
    }
}
