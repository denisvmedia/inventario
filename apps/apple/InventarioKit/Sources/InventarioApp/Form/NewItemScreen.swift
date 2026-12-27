import SwiftUI

/// The form for a new item, in a sheet.
struct NewItemScreen: View {
    private let workspace: Workspace
    private let start: NewItem

    init(_ workspace: Workspace, start: NewItem) {
        self.workspace = workspace
        self.start = start
    }

    var body: some View {
        FormPage(title: .Form.newItem) { FormModel(.new(start.id), start: start, in: workspace) }
    }
}
