import SwiftUI

/// The ready-made item types for collections.
struct CollectionSetScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Collection set"), symbol: "books.vertical",
            "Here you will add or remove the ready-made item types for collections.",
            capability: "inventory.collection-set"
        )
    }
}
