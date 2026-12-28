import InventarioCore
import SwiftUI

/// A tap chooses a row. A swipe can also restore just one without entering edit mode.
struct TrashScreen: View {
    private enum Removal { case selected, all }

    private struct Request: Equatable {
        let version: Int
        let kind: TrashKind
    }

    @Environment(Banners.self) private var banners: Banners?
    @State private var list = TrashList()
    @State private var kind = TrashKind.items
    @State private var editing: EditMode = .inactive
    @State private var selection: Set<String> = []
    @State private var submission = Submission()
    @State private var question: Removal?
    @State private var result: TrashResult?
    private let workspace: Workspace

    init(_ workspace: Workspace) { self.workspace = workspace }

    var body: some View {
        List(selection: editing.isEditing ? $selection : nil) {
            Group {
                Picker(.Trash.trash, selection: $kind) {
                    Text(.Trash.items).tag(TrashKind.items)
                    Text(.Trash.files).tag(TrashKind.files)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("trash-kinds")
                .listRowBackground(Color.clear)
                if let failure = result?.interruption { ErrorText(failure.text) }
                if let failed = result?.failed, !failed.isEmpty { refusals(failed) }
                ForEach(list.rows) { entry in
                    row(entry).tag(entry.id)
                }
                if let failure = list.failure {
                    FailureRow(failure) { Task { await list.load(kind, in: workspace) } }
                } else if list.hasMore {
                    ProgressLine()
                        .task(id: list.rows.count) {
                            if !list.rows.isEmpty { await list.load(kind, in: workspace) }
                        }
                } else if list.rows.isEmpty {
                    EmptyState(Text(.Trash.trashEmpty), symbol: "trash").listRowBackground(Color.clear)
                }
            }
            .listRowBackground(Color.brandSurface)
        }
        .pageList(selection.isEmpty ? .Trash.trash : .Trash.selectedCount(selection.count))
        .refreshable { await reload() }
        .toolbar { tools }
        .environment(\.editMode, $editing)
        .disabled(submission.isBusy)
        .asks(.constant(nil), with: submission)
        .onChange(of: editing) { if !editing.isEditing { selection.removeAll() } }
        .onChange(of: kind) { result = nil }
        .task(id: Request(version: workspace.version, kind: kind)) { await reload() }
    }

    private func reload() async {
        editing = .inactive
        selection.removeAll()
        await list.load(kind, in: workspace, reset: true)
    }

    @ViewBuilder private func row(_ entry: TrashEntry) -> some View {
        if editing.isEditing {
            label(entry)
        } else {
            Button {
                editing = .active
                selection = [entry.id]
            } label: {
                label(entry)
            }
            .accessibilityIdentifier("trash-entry")
            .accessibilityHint(Text(.Trash.select))
            .swipeActions(edge: .leading) {
                Button(.Trash.restoreItem, systemImage: "arrow.counterclockwise") {
                    change([entry.id], purge: false)
                }
                .tint(.accentColor)
            }
        }
    }

    private func label(_ entry: TrashEntry) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: entry.name).foregroundStyle(Color.primary)
                if let until = entry.until {
                    Text(.Trash.keptUntil(until.formatted(date: .abbreviated, time: .omitted)))
                        .font(.note).foregroundStyle(.brandMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            let file = entry.isPhoto ? "photo" : "doc"
            Image(systemName: kind == .items ? ItemType.symbol(of: entry.type) : file).foregroundStyle(.tint)
        }
        .labelStyle(.row)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        if workspace.canWrite && !list.rows.isEmpty {
            ToolbarItem(placement: .primaryAction) { EditButton() }
            if !selection.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(.Trash.restoreItem, systemImage: "arrow.counterclockwise") {
                        change(selection.sorted(), purge: false)
                    }
                    .accessibilityIdentifier("restore-selection")
                }
            }
            if workspace.canManagePlaces && (!editing.isEditing || !selection.isEmpty) {
                ToolbarItem(placement: .primaryAction) { removeButton }
            }
        }
    }

    private var removeButton: some View {
        let title: LocalizedStringResource = selection.isEmpty ? .Trash.emptyTrash : .Trash.deleteForever
        return Button(title, systemImage: "trash", role: .destructive) {
            question = selection.isEmpty ? .all : .selected
        }
        .accessibilityIdentifier("trash-remove")
        .confirmationDialog(
            Text(title), isPresented: Binding { question != nil } set: { if !$0 { question = nil } },
            titleVisibility: .visible, presenting: question
        ) { action in
            Button(title, role: .destructive) {
                switch action {
                case .all: empty()
                case .selected: change(selection.sorted(), purge: true)
                }
            }
            Button(.Common.cancel, role: .cancel) {}
        } message: { action in
            Text(action == .all ? .Trash.emptyTrashConfirmation : .Trash.deleteForeverConfirmation(selection.count))
        }
    }

    private func refusals(_ failed: [TrashResult.Refusal]) -> some View {
        Section {
            ForEach(failed) { refusal in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: refusal.name)
                    Text(refusal.reason).font(.note).foregroundStyle(.brandMuted)
                }
            }
        } header: {
            SectionName(.Trash.bulkFailed(failed.count))
        }
    }

    private func change(_ ids: [String], purge: Bool) {
        let kind = kind
        submission.run {
            try await workspace.connection.changeTrash(kind, in: workspace.inventory, ids: ids, purge: purge)
        } onSuccess: { answer in
            result = answer
            if !answer.changed.isEmpty {
                banners?.show(purge ? .Trash.deleted : (kind == .items ? .Trash.itemRestored : .Trash.fileRestored))
            }
            workspace.reload()
        }
    }

    private func empty() {
        submission.run {
            try await workspace.connection.emptyTrash(in: workspace.inventory)
        } onSuccess: {
            result = nil
            banners?.show(.Trash.deleted)
            workspace.reload()
        }
    }
}

private extension TrashResult.Refusal {
    var reason: LocalizedStringResource {
        switch code {
        case "lent_out": .Trash.bulkLent
        case "in_trash", "not_found": .Trash.bulkMissing
        default: .Trash.bulkRefused
        }
    }
}
