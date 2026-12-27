import InventarioCore
import SwiftUI

/// Photos and documents over the whole window. `start` is the position of the first one.
struct ViewerScreen: View {
    init(_ workspace: Workspace, files: [Attachment], start: Int, item: String?) {}

    var body: some View {
        ModalPlaceholder(
            title: Text(verbatim: "Files"), symbol: "photo",
            text: "Here you will look at photos and documents.",
            capability: "viewer.photos"
        )
    }
}
