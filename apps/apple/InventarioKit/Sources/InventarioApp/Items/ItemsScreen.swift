import InventarioCore
import SwiftUI

/// An item list: the root of the tab Items, and the items that a query finds.
struct ItemsScreen: View {
    @Environment(\.open) private var open
    @State private var list = Once<ItemList>()
    private let workspace: Workspace
    private let query: String

    init(_ workspace: Workspace, query: String = "") {
        self.workspace = workspace
        self.query = query
    }

    var body: some View {
        ItemListPage(list: list.value(makeList), workspace: workspace)
    }

    private func makeList() -> ItemList {
        let list = ItemList(
            query.isEmpty ? CatalogQuery() : CatalogQuery(text: query), kept: ItemList.kept(open.kept),
            in: workspace.inventory, service: workspace.connection, places: { [workspace] in workspace.placeOrder }
        )
        open.keep(list)
        return list
    }
}

/// The page around a list, with the search, the filters and what a person can do with an item.
struct ItemListPage: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.depth) private var depth
    @Environment(\.returns) private var returns
    @Environment(\.open) private var open
    @State private var isFiltering = false
    @State private var pending: PendingAction?
    let list: ItemList
    let workspace: Workspace

    var body: some View {
        ListPage(
            title, text: Binding { list.query.search } set: { text in list.change { $0.search = text } },
            prompt: prompt, filter: ListFilter(count: list.filterCount) { isFiltering = true },
            pinned: list.isFiltered ? AnyView(FilterRow(list: list, workspace: workspace)) : nil,
            isBusy: list.catalog.isLoading && list.catalog.rows != nil,
            // Whoever can add items has the camera button, which reads labels, too.
            scanLabel: workspace.canWrite ? nil : { open(.scan(area: nil)) }, selection: list.selection
        ) {
            ItemListContent(list: list, workspace: workspace) { action, item in
                pending = PendingAction(action: action, item: item)
            } header: {
            }
        }
        // Around the page, because its parts change with the width of the window, and a sheet has to stay open then.
        .modifier(ItemSelectionLayer(list: list, workspace: workspace))
        .modifier(ItemActionLayer(pending: $pending, workspace: workspace))
        .sheet(isPresented: $isFiltering) {
            FilterSheet(list: list, workspace: workspace) { open(.items(query: $0.text)) }
        }
        .environment(\.newItemArea, list.query.area)
        .onChange(of: returns[.items]) { if depth == 0 { list.returnToStart() } }
    }

    private var title: Text {
        workspace.name(of: list.start).map { Text(verbatim: $0) } ?? Text(.Shell.items)
    }

    private var prompt: Text {
        // A long text would be cut off after its first word.
        if typeSize.isAccessibilitySize { return Text(.Shell.items) }
        if let subject = workspace.name(of: list.start) { return Text(.Items.searchIn(subject)) }
        if let total = list.total, total > 0, list.query == CatalogQuery({ $0.sort = list.query.sort }) {
            return Text(.Items.searchItemCount(total))
        }
        return Text(.Items.search)
    }
}
