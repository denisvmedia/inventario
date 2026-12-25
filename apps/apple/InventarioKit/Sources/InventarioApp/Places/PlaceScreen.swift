import InventarioCore
import SwiftUI

/// A location or an area.
struct PlaceScreen: View {
    init(_ workspace: Workspace, kind: PlaceKind, id: String) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Place"), symbol: "house",
            "Here you will see one location or one area with its items, its areas and its files.",
            capability: "places.page"
        )
    }
}
