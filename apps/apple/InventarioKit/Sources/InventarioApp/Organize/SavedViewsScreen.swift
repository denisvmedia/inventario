import SwiftUI

/// The saved item lists.
struct SavedViewsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Saved views"), symbol: "bookmark",
            "Here you will open, share and rename the lists that you have saved.",
            capability: "organize.saved-views"
        )
    }
}
