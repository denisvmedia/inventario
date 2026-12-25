import SwiftUI

/// The form for a draft, in a sheet.
struct DraftScreen: View {
    init(_ workspace: Workspace, id: String) {}

    var body: some View {
        ModalPlaceholder(
            title: Text(verbatim: "Draft"), symbol: "pencil",
            text: "Here you will finish a draft from the inbox.",
            capability: "form.save-draft"
        )
    }
}
