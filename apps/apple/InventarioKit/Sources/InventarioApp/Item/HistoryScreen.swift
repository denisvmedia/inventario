import SwiftUI

/// Who changed an item, and when.
struct HistoryScreen: View {
    init(_ workspace: Workspace, item: String) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "History"), symbol: "clock.arrow.circlepath",
            "Here you will see who changed the item, what they changed and when.",
            capability: "item.history"
        )
    }
}
