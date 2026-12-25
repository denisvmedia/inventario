import InventarioCore
import SwiftUI

/// What a person can do with an item without opening it.
enum ItemAction: Hashable {
    case status, area, trash, select
}

/// The menu of an item in a list. A person who may only look finds nothing in it that changes something.
struct ItemMenu: View {
    let canWrite: Bool
    let open: () -> Void
    let act: (ItemAction) -> Void

    var body: some View {
        Button(.Items.openItem, systemImage: "arrow.up.forward.square", action: open)
        if canWrite {
            Section {
                Button(.Items.changeStatus, systemImage: "checkmark.circle.badge.questionmark") { act(.status) }
                Button(.Items.moveToArea, systemImage: "arrow.right.square") { act(.area) }
                Button(.Items.chooseSeveral, systemImage: "checkmark.circle") { act(.select) }
            }
            Section {
                Button(.Items.moveToTrash, systemImage: "trash", role: .destructive) { act(.trash) }
            }
        }
    }
}

/// An action that waits for its sheet or for an answer.
struct PendingAction: Identifiable {
    let action: ItemAction
    let item: ListedItem

    var id: ItemAction { action }
}

/// Shows what an action needs: a question before an item goes to Trash, and a sheet for the others.
struct ItemActionLayer: ViewModifier {
    @Binding var pending: PendingAction?
    let workspace: Workspace
    @State private var unwanted: ListedItem?

    func body(content: Content) -> some View {
        content
            .alert(
                Text(.Items.moveToTrash), isPresented: isPending { $0 == .trash }, presenting: pending
            ) { pending in
                Button(.Items.moveToTrash, role: .destructive) { unwanted = pending.item }
                    .accessibilityIdentifier("confirm-trash")
                Button(.Common.cancel, role: .cancel) {}
            } message: { pending in
                Text(.Items.trashItemConfirmation(pending.item.name))
            }
            .sheet(isPresented: isPending { $0 != .trash }) {
                if let pending {
                    if pending.action == .status {
                        LoadedStatusSheet(id: pending.item.id, workspace: workspace)
                    } else {
                        unbuilt(pending.action)
                    }
                }
            }
            .modifier(TrashFromList(item: $unwanted, workspace: workspace))
    }

    private func isPending(_ matches: @escaping (ItemAction) -> Bool) -> Binding<Bool> {
        Binding { pending.map { matches($0.action) } ?? false } set: { if !$0 { pending = nil } }
    }

    /// The actions whose sheets are not built yet.
    private func unbuilt(_ action: ItemAction) -> some View {
        NavigationStack {
            if action == .area {
                ModalPlaceholder(
                    title: Text(.Items.moveToArea), symbol: "arrow.right.square",
                    text: "Here you will choose where the item is now.", capability: "bulk.move-area"
                )
            } else {
                ModalPlaceholder(
                    title: Text(.Items.chooseSeveral), symbol: "checkmark.circle",
                    text: "Here you will select several items and change them together.", capability: "bulk.select"
                )
            }
        }
        .presentationDetents([.medium])
    }
}
