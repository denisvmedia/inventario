import SwiftUI

/// The camera over the whole window, and then the form with its pictures.
struct ScanScreen: View {
    init(_ workspace: Workspace) {}

    var body: some View {
        ModalPlaceholder(
            title: Text(verbatim: "Scan item"), symbol: "camera",
            text: "Here the camera will open. The form for the new item then has the photos.",
            capability: "camera.capture"
        )
    }
}
