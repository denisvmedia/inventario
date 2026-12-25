import SwiftUI

/// The items that one scan of several things has found.
struct BatchScreen: View {
    init(_ workspace: Workspace, id: String) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Found items"), symbol: "text.viewfinder",
            "Here you will choose which of the items found in a scanned file become drafts.",
            capability: "inbox.batch-review"
        )
    }
}
