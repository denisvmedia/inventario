import SwiftUI

/// Background tasks of the server that have failed.
struct FailedJobsScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Failed tasks"), symbol: "exclamationmark.arrow.triangle.2.circlepath",
            "Here you will see tasks of the server that failed, and start them again.",
            capability: "inventory.failed-jobs"
        )
    }
}
