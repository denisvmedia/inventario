import InventarioCore
import SwiftUI

/// The photos, plans and papers of a place.
struct PlaceFilesView: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    @Environment(Uploads.self) private var uploads: Uploads?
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

    private var grid: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
            ForEach(files.rows ?? []) { file in
                Button { show(file) } label: { FileTile(file: file, others: files.others(of: file)) }
                    .buttonStyle(QuietPress())
                    .modifier(HeldFile(file: file, groups: actions(with: file)) { act($0, file) })
                    .overlay(alignment: .topTrailing) {
                        if files.acts.busy.contains(file.id) { ProgressView().padding(12) }
                    }
                    .onAppear { if files.isNearEnd(file.id) { Task { await files.loadMore() } } }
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

    private var columns: [GridItem] {
        // Not every file has a line about what else it belongs to.
        GridSize.columns(ListForm(.tiles, in: layout, scale: 1).columns, alignment: .top)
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
