import SwiftUI

/// The form for a change of an item, in a sheet.
struct EditItemScreen: View {
    init(_ workspace: Workspace, id: String) {}

    var body: some View {
        ModalPlaceholder(
            title: Text(verbatim: "Edit item"), symbol: "pencil",
            text: "Here you will change an item.",
            capability: "form.edit"
        )
    }
}
