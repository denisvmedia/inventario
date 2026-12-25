import InventarioCore
import SwiftUI

/// The status of an item in a list. The list knows only a part of the item, so the form waits for the rest.
struct LoadedStatusSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var item: Item?
    @State private var failure: Failure?
    @State private var attempt = 0
    let id: Item.ID
    let workspace: Workspace

    var body: some View {
        if let item {
            StatusSheet(item, currency: workspace.inventory.currency) { change in
                try await ItemActs(id, in: workspace).change(change, of: item)
            }
        } else {
            NavigationStack {
                ZStack {
                    Color.brandBackground.ignoresSafeArea()
                    if let failure { FailureRow(failure) { attempt += 1 } } else { ProgressLine() }
                }
                .navigationTitle(Text(.Items.changeStatus))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(.Common.cancel, role: .cancel) { dismiss() }.accessibilityIdentifier("cancel")
                    }
                }
            }
            .task(id: attempt) {
                failure = nil
                do {
                    item = try await workspace.connection.item(id, in: workspace.inventory)
                } catch {
                    if !Task.isCancelled { failure = error as? Failure ?? .unexpected }
                }
            }
        }
    }
}

/// Moves an item of a list to Trash after the question of the list.
struct TrashFromList: ViewModifier {
    @Environment(Banners.self) private var banners: Banners?
    @State private var acts: ItemActs?
    /// The item that the person has agreed to move. It is nil again when the move has started.
    @Binding var item: ListedItem?
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .onChange(of: item?.id) {
                guard let id = item?.id else { return }
                item = nil
                let acts = ItemActs(id, in: workspace)
                self.acts = acts
                acts.moveToTrash { banners?.show(.Item.movedToTrash) }
            }
            .onChange(of: acts?.trash.failure) { _, failure in
                if let failure { banners?.show(failure.text) }
            }
    }
}
