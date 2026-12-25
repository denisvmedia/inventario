import SwiftUI

/// Deleted items and files.
struct TrashScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Trash"), symbol: "trash",
            "Here you will restore items and files that were deleted.",
            capability: "trash.restore"
        )
    }
}
