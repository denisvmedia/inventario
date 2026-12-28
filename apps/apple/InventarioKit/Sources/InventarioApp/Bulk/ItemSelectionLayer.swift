import InventarioCore
import SwiftUI

/// The bottom bar acts on the loaded items, in their current order. A sheet keeps the selection it opened with
/// even if another answer arrives while it is in sight.
struct ItemSelectionLayer: ViewModifier {
    private struct Request: Identifiable {
        let id: BulkTask
        let items: [ListedItem]
    }

    @Environment(\.open) private var open
    @Environment(\.isCovered) private var isCovered
    @Environment(Home.self) private var home: Home?
    @State private var isVisible = false
    @State private var request: Request?
    let list: ItemList
    let workspace: Workspace

    func body(content: Content) -> some View {
        content
            .selectionBar(
                list.selection, isBusy: list.selection.isActive && list.answered != list.query,
                selectAll: { list.selection.choose(Set(list.selectable.map(\.id))) },
                actions: [
                    SelectionAction(id: "move-area", title: .Items.moveToArea, symbol: "arrow.right.square") {
                        begin(.area)
                    },
                    SelectionAction(id: "change-tags", title: .Bulk.changeTags, symbol: "tag") { begin(.tags) },
                    SelectionAction(
                        id: "trash-selected", title: .Items.moveToTrash, symbol: "trash", role: .destructive
                    ) { begin(.trash) }
                ],
                more: more
            )
            .onAppear { isVisible = true }
            .onDisappear { isVisible = false }
            .focusedSceneValue(\.trashSelection, trashKey)
            .background {
                if acceptsKeys {
                    SelectionKeys(trash: trashKey, end: list.selection.end)
                        .frame(width: 0, height: 0)
                }
            }
            .sheet(item: $request) { chosen in
                BulkSheet(task: chosen.id, items: chosen.items, workspace: workspace) { list.selection.end() }
            }
            .onChange(of: workspace.canWrite, initial: true) {
                if !workspace.canWrite {
                    list.selection.end()
                    request = nil
                }
            }
    }

    private var acceptsKeys: Bool {
        isVisible && !isCovered && home?.isChoosing != true && home?.navigator?.modal == nil
            && request == nil && workspace.canWrite && list.selection.isActive
    }

    private var trashKey: KeyboardAction? {
        guard acceptsKeys, !list.selection.ids.isEmpty, list.answered == list.query else { return nil }
        return KeyboardAction { begin(.trash) }
    }

    private func begin(_ task: BulkTask) {
        let items = list.selected
        guard workspace.canWrite, !items.isEmpty else { return }
        request = Request(id: task, items: items)
    }

    private var more: [SelectionAction] {
        var actions = [
            SelectionAction(
                id: "bulk-status", title: .Items.changeStatus, symbol: "checkmark.circle.badge.questionmark"
            ) { begin(.status) },
            SelectionAction(id: "bulk-type", title: .Bulk.changeType, symbol: "square.grid.2x2") { begin(.type) }
        ]
        if workspace.canMoveItems {
            actions.append(SelectionAction(id: "bulk-inventory", title: .Bulk.moveToInventory, symbol: "shippingbox") {
                begin(.inventory)
            })
        }
        actions.append(SelectionAction(id: "bulk-labels", title: .Places.printLabels, symbol: "qrcode") {
            open(.labels(.items(list.selected.map(\.id))))
        })
        actions.append(SelectionAction(id: "bulk-report", title: .Bulk.webInsurance, symbol: "doc.text") {
            open(.insurance(.items(list.selected.map(\.id))))
        })
        return actions
    }
}
