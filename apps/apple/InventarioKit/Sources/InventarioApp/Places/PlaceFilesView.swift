import InventarioCore
import SwiftUI

/// The photos, plans and papers of a place.
struct PlaceFilesView: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    @Environment(Uploads.self) private var uploads: Uploads?
    @State private var sight = Once<ListSight>()
    let files: PlaceFiles
    let workspace: Workspace
    let attaching: Attaching

    var body: some View {
        let waiting = uploads?.files(for: workspace.target(files.id, files.kind.uploads)) ?? []
        ScrollView {
            VStack(spacing: 16) {
                if !waiting.isEmpty { PageSection { UploadsRow(waiting) } }
                if let failure = files.failure {
                    FailureRow(failure) { workspace.reload() }
                } else if files.rows == nil {
                    ProgressLine()
                } else if files.rows?.isEmpty == true, waiting.isEmpty {
                    empty
                }
                grid
                ending
            }
            .padding(.horizontal, BarSize.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .pageBackground()
        .refreshable {
            workspace.reload()
            await files.finish(workspace.version)
        }
        .task(id: workspace.version) { await files.load(workspace.version) }
        .modifier(FileActsLayer(acts: files.acts, workspace: workspace))
    }

    private var empty: some View {
        ContentUnavailableView {
            Label { Text(.Item.noFiles) } icon: { Image(systemName: "doc.on.doc").foregroundStyle(.tint) }
        } description: {
            if workspace.canWrite { Text(.Places.noPlaceFilesHint).foregroundStyle(.brandMuted) }
        } actions: {
            if workspace.canWrite {
                AttachMenu(attaching: attaching) { Label(.Places.addFiles, systemImage: "plus") }
                    .modifier(FirstStep())
                    .accessibilityIdentifier("add-first-files")
            }
        }
        .padding(.vertical, 24)
    }

    /// The same tiles as in the tab Files. The list with a choice of several files is there only.
    private var grid: some View {
        let form = ListForm(.tiles, in: layout, scale: 1)
        let sight = sight.value { ListSight() }
        // Not every file has a line about what else it belongs to.
        return LazyVGrid(columns: GridSize.columns(form.columns, gap: form.gap, alignment: .top), spacing: form.gap) {
            ForEach(files.rows ?? []) { file in
                FileCell(
                    file: file, owners: files.others(of: file), kind: form.kind, card: CardSize(scale: 1),
                    groups: actions(with: file), isBusy: files.acts.busy.contains(file.id), isSelected: nil,
                    sight: sight, open: { show(file) }, act: { act($0, file) },
                    nearEnd: { if files.isNearEnd(file.id) { Task { await files.loadMore() } } }
                )
            }
        }
    }

    private func actions(with file: Attachment) -> [[FileAction]] {
        file.actions(others: files.others(of: file), canWrite: workspace.canWrite, isInPlace: true)
    }

    private func act(_ action: FileAction, _ file: Attachment) {
        if case .open(let owner) = action {
            if let route = owner.route { open(route) }
        } else {
            files.acts.begin(action, with: file)
        }
    }

    @ViewBuilder private var ending: some View {
        if let failure = files.nextFailure {
            FailureRow(failure) { Task { await files.loadMore() } }
        } else if files.hasMore {
            ProgressLine()
        }
    }

    /// The viewer has all files that are loaded.
    private func show(_ file: Attachment) {
        guard let rows = files.rows, let start = rows.firstIndex(where: { $0.id == file.id }) else { return }
        workspace.items.sources.current = .list(file.id)
        open(.viewer(files: rows, start: start, item: nil))
    }
}
