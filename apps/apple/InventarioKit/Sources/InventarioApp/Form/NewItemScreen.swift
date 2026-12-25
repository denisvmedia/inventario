import SwiftUI

/// The form for a new item, in a sheet.
struct NewItemScreen: View {
    init(_ workspace: Workspace, start: NewItem) {}

    var body: some View {
        ModalPlaceholder(
            title: Text(verbatim: "Add item"), symbol: "plus",
            text: "Here you will enter a new item.",
            capability: "form.create"
        )
    }
}
