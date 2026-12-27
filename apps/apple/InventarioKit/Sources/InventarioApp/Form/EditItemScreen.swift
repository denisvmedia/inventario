import SwiftUI

/// The form for a change of an item, in a sheet.
struct EditItemScreen: View {
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
    }

    var body: some View {
        FormPage(title: .Form.editItem) { FormModel(.item(id), in: workspace) }
    }
}
