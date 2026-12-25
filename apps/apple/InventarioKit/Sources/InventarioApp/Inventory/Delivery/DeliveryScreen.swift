import SwiftUI

/// The delivery of documents from Paperless-ngx.
struct DeliveryScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Document delivery"), symbol: "tray.and.arrow.down",
            "Here you will connect Paperless-ngx, so that its documents come to the inbox.",
            capability: "delivery.setup"
        )
    }
}
