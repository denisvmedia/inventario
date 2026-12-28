import InventarioCore
import SwiftUI

enum BulkTask {
    case area, inventory, type, status, tags, trash
}

/// The same choices apply to one item from its page or a whole selection from a list.
struct BulkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.close) private var close
    @Environment(Banners.self) private var banners: Banners?
    @State private var isBusy = false
    @State private var refusals: Refusals?
    let task: BulkTask
    let items: [ListedItem]
    let workspace: Workspace
    var endSelection: () -> Void = {}

    private var count: LocalizedStringResource { .Places.itemCount(items.count) }

    var body: some View {
        Group {
            if let refusals {
                RefusalSheet(refusals: refusals)
            } else if isBusy {
                ProgressView { Text(count) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .pageBackground()
            } else {
                choice
            }
        }
        .interactiveDismissDisabled(isBusy)
    }

    @ViewBuilder private var choice: some View {
        switch task {
        case .area:
            BulkAreaSheet(workspace: workspace, apply: apply)
        case .inventory:
            MoveInventorySheet(count: count, workspace: workspace, apply: apply)
        case .type:
            BulkTypeSheet(workspace: workspace, apply: apply)
        case .status:
            BulkStatusSheet(count: count, apply: apply)
        case .tags:
            TagChangeSheet(count: count, tags: workspace.tags, isBusy: false, failure: nil) {
                apply(.tags(add: $0.added, remove: $0.removed))
            }
        case .trash:
            NavigationStack {
                ScrollView {
                    VStack(spacing: 24) {
                        Text(.Bulk.trashItemsConfirmation(String(localized: count)))
                        Button(.Items.moveToTrash, role: .destructive) { apply(.trash) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("confirm-trash")
                    }
                    .padding()
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { BulkCancel() }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func apply(_ change: ItemChange) {
        guard workspace.canWrite, !isBusy, !items.isEmpty else { return }
        isBusy = true
        Task {
            let result = await workspace.connection.apply(change, to: items.map(\.id), in: workspace.inventory)
            isBusy = false
            endSelection()
            if result.failure != nil || !result.refused.isEmpty {
                let names = Dictionary(items.map { ($0.id, $0.name) }) { first, _ in first }
                refusals = Refusals(
                    title: .Bulk.bulkFailed(result.refused.count),
                    rows: result.refused.map {
                        Refusals.Row(name: names[$0.id] ?? ($0.name.isBlank ? $0.id : $0.name), reason: $0.reason)
                    },
                    stopped: result.failure, changed: result.changed.count
                )
            } else {
                dismiss()
                banners?.show(.Bulk.bulkChanged(result.changed.count))
            }
            if change.closesItem { close.items(Set(result.changed)) }
            workspace.reload()
        }
    }
}

struct BulkCancel: ToolbarContent {
    @Environment(\.dismiss) private var dismiss

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(.Common.cancel, role: .cancel) { dismiss() }.accessibilityIdentifier("cancel")
        }
    }
}

private struct BulkStatusSheet: View {
    @State private var status = BulkStatus(today: .today(in: .current))
    @FocusState private var focus: Field?
    let count: LocalizedStringResource
    let apply: (ItemChange) -> Void

    private enum Field { case note }

    var body: some View {
        SheetPage(
            title: .Items.changeStatus, isBusy: false, isEdited: status.value != .inUse, error: nil, focus: focus
        ) {
            Section {
                Picker(selection: $status.value) {
                    ForEach(BulkStatus.choices, id: \.self) { value in
                        Text(value.label)
                            .tag(value)
                            .accessibilityIdentifier("status-\(value.rawValue)")
                    }
                } label: {
                    Text(.Items.filterStatus)
                }
                .pickerStyle(.inline)
                .labelsHidden()
                .listRowBackground(Color.brandSurface)
            } header: {
                Text(count).textCase(nil)
            }
            if status.value != .inUse {
                Section {
                    DatePicker(selection: date, displayedComponents: .date) { Text(.Item.statusDate) }
                        .environment(\.timeZone, .gmt)
                        .listRowBackground(Color.brandSurface)
                        .accessibilityIdentifier("status-date")
                    LongFieldRow(.Item.notes, text: $status.note, focus: $focus, .note)
                        .accessibilityIdentifier("status-note")
                }
            }
        } action: {
            MainButton(.Common.save, isBusy: false) { apply(.status(status)) }
        }
    }

    private var date: Binding<Date> { Binding { status.date.start } set: { status.date = Day(utc: $0) } }
}

private struct BulkTypeSheet: View {
    let workspace: Workspace
    let apply: (ItemChange) -> Void

    var body: some View {
        NavigationStack {
            BulkChoices { try await workspace.connection.itemTypes(of: workspace.inventory) } rows: { types in
                ChoicePage(title: .Bulk.changeType, count: types.count) { text in
                    ForEach(types.filter { $0.label.isFound(by: text) }, id: \.slug) { type in
                        ChoiceRow(text: Text(verbatim: type.label), symbol: type.symbol, isChosen: false) {
                            apply(.type(type.slug))
                        }
                        .accessibilityIdentifier("type-\(type.slug)")
                    }
                    if types.isEmpty { Text(.Bulk.typesEmpty) }
                }
            }
            .toolbar { BulkCancel() }
        }
    }
}
