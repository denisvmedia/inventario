import SwiftUI

/// The root of the tab Activity.
struct ActivityScreen: View {
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        PlaceholderPage(
            Text(.Shell.activity), symbol: "clock", "Here you will see warranties, loans, services and maintenance.",
            capability: "activity.lists"
        )
        .refreshable { workspace.reload() }
        .rootBar(.Shell.activity)
    }
}
