import InventarioCore
import SwiftUI

/// A sheet in which a person finds one item. It looks through all items, also the ones that are no longer in use.
struct ItemPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var made = Once<ItemList>()
    let workspace: Workspace
    /// Offers "No value" above the items, for a field that can be empty.
    var offersNone = false
    /// Items that make no sense here, such as the one that the choice is for.
    var excluded: Set<ListedItem.ID> = []
    /// Gets nil for "No value".
    let choose: (ListedItem?) -> Void

    var body: some View {
        let list = made.value {
            ItemList(CatalogQuery { $0.isActiveOnly = false }, in: workspace.inventory, service: workspace.connection)
        }
        NavigationStack {
            rows(of: list)
                .scrollContentBackground(.hidden)
                .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
                .navigationTitle(Text(.Items.chooseItem))
                .navigationBarTitleDisplayMode(.inline)
                .searchable(
                    text: Binding { list.query.search } set: { text in list.change { $0.search = text } },
                    placement: .navigationBarDrawer(displayMode: .always), prompt: Text(.Items.search)
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }.accessibilityIdentifier("close")
                    }
                }
        }
        .modifier(ItemListLoading(list: list, workspace: workspace))
    }

    private func rows(of list: ItemList) -> some View {
        let looks = ItemLooks(workspace)
        let items = (list.catalog.rows ?? []).filter { !excluded.contains($0.id) }
        return List {
            Group {
                if offersNone, list.query.search.isEmpty {
                    Button { finish(nil) } label: { Text(.Items.noValue).foregroundStyle(Color.primary) }
                        .accessibilityIdentifier("no-value")
                }
                ForEach(items) { item in
                    Button { finish(item) } label: { ItemRow(look: looks.look(of: item)).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 86 }
                        .accessibilityIdentifier("pick-item")
                        .onAppear {
                            if list.catalog.tail.contains(item.id) { Task { _ = await list.catalog.loadMore() } }
                        }
                }
            }
            .listRowBackground(Color.brandSurface)
            ending(of: list, isEmpty: items.isEmpty).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
    }

    @ViewBuilder private func ending(of list: ItemList, isEmpty: Bool) -> some View {
        if let failure = list.catalog.failure {
            FailureRow(failure) { workspace.reload() }
        } else if let failure = list.catalog.nextFailure {
            FailureRow(failure) { Task { _ = await list.catalog.loadMore() } }
        } else if list.catalog.hasMore || list.catalog.rows == nil {
            // The last items can be among the excluded ones, and then none of the rows asks for the next page.
            ProgressLine().task(id: list.catalog.rows?.count ?? -1) { _ = await list.catalog.loadMore() }
        } else if isEmpty, !list.catalog.isLoading {
            EmptyState(Text(list.query.search.isEmpty ? .Items.noItemsHere : .Items.noItems), symbol: "shippingbox")
        }
    }

    private func finish(_ item: ListedItem?) {
        choose(item)
        dismiss()
    }
}
