import SwiftUI

/// The members of the inventory.
struct MembersScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Members"), symbol: "person.2",
            "Here you will see who has access to the inventory, and invite others.",
            capability: "members.list"
        )
    }
}
