import SwiftUI

/// The reports of the inventory.
struct ReportsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Reports"), symbol: "chart.pie",
            "Here you will see what your things are worth, by place and by type.",
            capability: "reports.summary"
        )
    }
}
