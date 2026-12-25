import SwiftUI

/// The tags of the inventory.
struct TagsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Tags"), symbol: "tag",
            "Here you will add, rename and delete tags.",
            capability: "organize.tags"
        )
    }
}
