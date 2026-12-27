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
    /// The action whose page is not built yet.
    @State private var unbuilt: PendingAction?

    func body(content: Content) -> some View {
        content
            .alert(
                Text(.Items.moveToTrash), isPresented: isPending { $0 == .trash }, presenting: pending
            ) { pending in
                Button(.Items.moveToTrash, role: .destructive) { unbuilt = pending }
                    .accessibilityIdentifier("confirm-trash")
                Button(.Common.cancel, role: .cancel) {}
            } message: { pending in
                Text(.Items.trashItemConfirmation(pending.item.name))
            }
            .sheet(isPresented: isPending { $0 != .trash }) { if let pending { sheet(pending) } }
            .sheet(item: $unbuilt, content: sheet)
    }

    private func isPending(_ matches: @escaping (ItemAction) -> Bool) -> Binding<Bool> {
        Binding { pending.map { matches($0.action) } ?? false } set: { if !$0 { pending = nil } }
    }

    private func sheet(_ pending: PendingAction) -> some View {
        NavigationStack {
            switch pending.action {
            case .status:
                ModalPlaceholder(
                    title: Text(.Items.changeStatus), symbol: "checkmark.circle",
                    text: "Here you will say that an item is sold, lost or given away.", capability: "item.status"
                )
            case .area:
                ModalPlaceholder(
                    title: Text(.Items.moveToArea), symbol: "arrow.right.square",
                    text: "Here you will choose where the item is now.", capability: "bulk.move-area"
                )
            case .trash:
                ModalPlaceholder(
                    title: Text(.Items.moveToTrash), symbol: "trash",
                    text: "The item is still in the list. Moving it to Trash is not built yet.",
                    capability: "item.trash"
                )
            case .select:
                ModalPlaceholder(
                    title: Text(.Items.chooseSeveral), symbol: "checkmark.circle",
                    text: "Here you will select several items and change them together.", capability: "bulk.select"
                )
            }
        }
        .presentationDetents([.medium])
    }
}
