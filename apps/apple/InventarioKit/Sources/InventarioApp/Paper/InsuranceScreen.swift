import SwiftUI

/// The insurance report.
struct InsuranceScreen: View {
    init(_ workspace: Workspace, scope: InsuranceScope) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Insurance report"), symbol: "doc.text",
            "Here you will print a report with photos and values for your insurance.",
            capability: "insurance.report"
        )
    }
}
