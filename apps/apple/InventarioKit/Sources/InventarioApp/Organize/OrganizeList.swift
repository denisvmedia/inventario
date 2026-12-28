import InventarioCore
import SwiftUI

struct OrganizeEntry {
    let name: String
    let detail: String
    var symbol: String?
    var color: TagColor?
    var query: String?
    var canEdit = true
    var deletion: Deletion?
}

/// A list the inventory keeps. Tapping the name edits a record except in Saved views, where it opens the list.
struct OrganizeList<Row: Identifiable & Sendable, Editor: View>: View where Row.ID == String {
    private struct Editing: Identifiable {
        let row: Row?
        let rows: [Row]
        var id: String? { row?.id }
    }

    @Environment(\.open) private var open
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var rows: [Row]?
    @State private var failure: Failure?
    @State private var editing: Editing?
    @State private var deletion: Deletion?
    @State private var submission = Submission()

    let workspace: Workspace
    let title: LocalizedStringResource
    let symbol: String
    let empty: LocalizedStringResource
    let hint: LocalizedStringResource
    var add: LocalizedStringResource?
    let load: (Connection, Inventory) async throws -> [Row]
    let entry: (Row, [Row]) -> OrganizeEntry
    @ViewBuilder let editor: (Row?, [Row]) -> Editor

    var body: some View {
        List {
            if let failure {
                FailureRow(failure) { workspace.reload() }.listRowBackground(Color.clear)
            }
            if let rows {
                if rows.isEmpty && failure == nil {
                    EmptyState(Text(empty), symbol: symbol, explanation: Text(hint)).listRowBackground(Color.clear)
                }
                ForEach(rows) { row in
                    line(row, in: rows).listRowBackground(Color.brandSurface)
                }
            } else if failure == nil {
                ForEach(0..<5, id: \.self) { _ in
                    label(OrganizeEntry(name: String(localized: title), detail: String(localized: hint)))
                        .redacted(reason: .placeholder).accessibilityHidden(true)
                        .listRowBackground(Color.brandSurface)
                }
            }
        }
        .pageList(title)
        .toolbar {
            if workspace.canWrite, let add, let rows {
                Button(add, systemImage: "plus") { editing = Editing(row: nil, rows: rows) }
                    .accessibilityIdentifier("organize-add")
            }
        }
        .disabled(submission.isBusy)
        .task(id: workspace.version) { await reload() }
        .refreshable { workspace.reload() }
        .sheet(item: $editing) { edit in
            if workspace.canWrite { editor(edit.row, edit.rows) }
        }
        .confirmDeletion($deletion, in: workspace, with: submission)
    }

    private func reload() async {
        do {
            let result = try await load(workspace.connection, workspace.inventory)
            try Task.checkCancellation()
            rows = result
            failure = nil
        } catch let error as Failure where !Task.isCancelled {
            failure = error
            workspace.missed(error)
        } catch { /* A newer request took over. */ }
    }

    private func line(_ row: Row, in all: [Row]) -> some View {
        let item = entry(row, all)
        let editable = workspace.canWrite && item.canEdit
        let isView = add == nil
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        func edit() { editing = Editing(row: row, rows: all) }
        func show() { if let query = item.query { open(.items(query: query)) } }
        return layout {
            if isView || editable {
                Button { if isView { show() } else { edit() } } label: { label(item) }
                    .buttonStyle(.plain)
                    .disabled(isView && item.query == nil)
                    .accessibilityIdentifier("entry-\(row.id)")
            } else {
                label(item)
            }
            if isView && editable {
                Button(.Organize.editView, systemImage: "pencil", action: edit)
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityValue(Text(verbatim: item.name))
                    .accessibilityIdentifier("edit-\(row.id)")
            } else if !isView && item.query != nil {
                Button(.Organize.show, action: show)
                    .frame(minHeight: 44)
                    .accessibilityValue(Text(verbatim: item.name))
                    .accessibilityIdentifier("show-\(row.id)")
            }
        }
        .buttonStyle(.borderless)
        .swipeActions(allowsFullSwipe: false) {
            if workspace.canWrite, let removal = item.deletion {
                Button(.Common.delete, systemImage: "trash", role: .destructive) { deletion = removal }
            }
        }
    }

    private func label(_ item: OrganizeEntry) -> some View {
        HStack(spacing: 12) {
            if let color = item.color {
                Circle().fill(color.swatch).frame(width: 14, height: 14).accessibilityLabel(Text(color.label))
            } else {
                Image(systemName: item.symbol ?? symbol).foregroundStyle(.tint).frame(width: 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.name)
                Text(verbatim: item.detail).font(.subheadline).foregroundStyle(.brandMuted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct Deletion {
    let message: LocalizedStringResource
    let change: OrganizationChange
    var reassign: ItemType?
    var targets: [ItemType] = []
}

extension View {
    /// Shared by the swipe action and the Delete button in the editor.
    func confirmDeletion(
        _ selection: Binding<Deletion?>, in workspace: Workspace, with submission: Submission,
        done: @escaping () -> Void = {}
    ) -> some View {
        let removal = selection.wrappedValue
        func remove(_ change: OrganizationChange) {
            guard workspace.canWrite else { return }
            submission.run {
                try await workspace.connection.organize(change, in: workspace.inventory)
            } onSuccess: {
                workspace.reload()
                done()
            }
        }
        return confirmationDialog(
            Text(removal?.message ?? .Common.delete),
            isPresented: Binding { selection.wrappedValue != nil } set: { if !$0 { selection.wrappedValue = nil } },
            titleVisibility: .visible, presenting: removal
        ) { deletion in
            if let type = deletion.reassign {
                ForEach(deletion.targets, id: \.id) { target in
                    Button(role: .destructive) { remove(.delete(type, movingTo: target)) } label: {
                        Text(verbatim: target.label)
                    }
                }
            } else {
                Button(.Common.delete, role: .destructive) { remove(deletion.change) }
                    .accessibilityIdentifier("confirm-delete")
            }
            Button(.Common.cancel, role: .cancel) {}
        }
        .alert(
            Text(submission.failure?.text ?? .Common.errorUnexpected),
            isPresented: Binding { submission.failure != nil } set: { if !$0 { submission.reset() } }
        ) {
            Button(.Common.close, role: .cancel) {}
        }
    }
}

func itemCount(_ count: Int) -> String { String(localized: .Places.itemCount(count)) }
