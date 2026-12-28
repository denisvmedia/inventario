import InventarioCore
import SwiftUI

struct SavedViewsScreen: View {
    let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        OrganizeList(
            workspace: workspace, title: .Settings.savedViews, symbol: "bookmark",
            empty: .Organize.viewsEmpty, hint: .Organize.viewsEmptyHint
        ) { connection, inventory in
            try await connection.savedViews(of: inventory)
        } entry: { view, _ in
            .init(
                name: view.name,
                detail: String(localized: view.isShared ? .Organize.viewShared : .Organize.viewPrivate),
                query: view.isBroken ? nil : view.query, canEdit: view.canEdit, deletion: view.deletion
            )
        } editor: { view, _ in
            if let view { ViewForm(workspace, view: view, query: view.query) }
        }
    }
}

private extension SavedView {
    var deletion: Deletion? {
        canDelete ? Deletion(message: .Organize.deleteNamedConfirmation(name), change: .delete(self)) : nil
    }
}

struct ViewForm: View {
    let workspace: Workspace
    let view: SavedView?
    let query: String
    @State private var shared: Bool

    init(_ workspace: Workspace, view: SavedView? = nil, query: String) {
        self.workspace = workspace
        self.view = view
        self.query = query
        _shared = State(initialValue: view?.isShared ?? false)
    }

    var body: some View {
        EntryForm(
            workspace, title: view == nil ? .Items.saveView : .Organize.editView, label: .Organize.viewName,
            name: view?.name, limit: 60, deletion: view?.deletion, saved: .Organize.viewSaved
        ) { name in
            .view(view, name: name, shared: shared, query: query)
        } fields: { _ in
            if workspace.canWrite {
                Toggle(isOn: $shared) {
                    Text(.Organize.viewShare)
                    Text(.Organize.viewShareHint)
                }
                .accessibilityIdentifier("share-view")
            }
        }
    }
}
