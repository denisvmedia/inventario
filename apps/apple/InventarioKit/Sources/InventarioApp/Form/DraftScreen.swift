import SwiftUI

/// The form for a draft, in a sheet.
struct DraftScreen: View {
    private let workspace: Workspace
    private let id: String

    init(_ workspace: Workspace, id: String) {
        self.workspace = workspace
        self.id = id
    }

    var body: some View {
        FormPage(title: .Form.editDraft) { FormModel(.draft(id), in: workspace) }
    }
}
