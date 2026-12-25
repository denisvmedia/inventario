import SwiftUI

/// The fields that the inventory adds to its items.
struct CustomFieldsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Custom fields"), symbol: "list.bullet.rectangle",
            "Here you will give items fields of your own.",
            capability: "organize.custom-fields"
        )
    }
}
