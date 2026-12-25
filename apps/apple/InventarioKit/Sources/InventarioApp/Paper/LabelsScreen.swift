import SwiftUI

/// Labels for items or areas.
struct LabelsScreen: View {
    init(_ workspace: Workspace, target: LabelTarget) {}

    var body: some View {
        PlaceholderPage(
            Text(verbatim: "Labels"), symbol: "qrcode",
            "Here you will print labels with a QR code for items and areas.",
            capability: "labels.print"
        )
    }
}
