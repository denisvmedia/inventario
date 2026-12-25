import SwiftUI

/// A copy of the personal data.
struct PersonalExportScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Your data"), symbol: "square.and.arrow.down",
            "Here you will ask for a copy of your personal data.",
            capability: "account.personal-export"
        )
    }
}
