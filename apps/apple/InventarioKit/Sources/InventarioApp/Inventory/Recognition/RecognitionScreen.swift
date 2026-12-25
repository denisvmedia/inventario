import SwiftUI

/// The service that reads photos and receipts.
struct RecognitionScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Recognition"), symbol: "sparkles",
            "Here you will choose the service that reads photos and receipts.",
            capability: "recognition.providers"
        )
    }
}
