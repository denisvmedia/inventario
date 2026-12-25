import SwiftUI

/// An item: next to its list on a wide window, and a page of its own everywhere else.
struct ItemScreen: View {
    @Environment(\.open) private var open
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
    }

    var body: some View {
        PlaceholderPage(
            Text(verbatim: id), symbol: "shippingbox",
            "Here you will see the photos, the facts and the notes of an item.", capability: "item.details"
        ) {
            Section {
                Button("History") { open(.history(item: id)) }.accessibilityIdentifier("history")
            }
        }
        .toolbar {
            if workspace.canWrite {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Edit") { open(.editItem(id: id)) }.accessibilityIdentifier("edit")
                }
            }
        }
    }
}
