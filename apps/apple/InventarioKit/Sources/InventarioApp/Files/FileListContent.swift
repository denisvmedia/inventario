import InventarioCore
import SwiftUI

/// All files of an inventory with everything around them: the uploads, the filters, the failure, the empty text and the
/// next page.
struct FileListContent: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.open) private var open
    @Environment(Uploads.self) private var uploads: Uploads?
    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @AppStorage(ListShape.keyOfFiles) private var shape = ListShape.tiles
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    let list: FileList
    let acts: FileActs
    let workspace: Workspace
    let chooseTags: () -> Void

    var body: some View {
        let form = ListForm(visit?.files ?? shape, in: layout, scale: scale)
        let cell = cell(form)
        Group {
            if form.kind == .rows {
                ListRows(list: list, form: form, selection: workspace.canWrite ? list.selection.ofList : nil) {
                    top(form)
                } bottom: {
                    bottom
                } cell: {
                    cell($0, $1)
                } line: { cell in
                    cell
                        .equatable()
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if workspace.canWrite {
                                Button(.Items.moveToTrash, systemImage: "trash") { cell.act(.trash) }.tint(.brandDanger)
                            }
                        }
                        // The system would write in white on a selected row of an iPad.
                        .foregroundStyle(Color(.label))
                        .listRowBackground(
                            cell.isSelected == true ? Color.accentColor.opacity(0.15) : Color.brandSurface
                        )
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 86 }
                }
                .environment(\.editMode, list.selection.editMode)
            } else {
                ListGrid(list: list, form: form, opened: nil, cell: cell) { top(form) } bottom: { bottom }
            }
        }
        .id(form.arrangement)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .refreshable {
            workspace.reload()
            await list.finish(workspace.version)
        }
        .modifier(FileListLoading(list: list, workspace: workspace))
        // The rows in sight can be near the end already, for example after a reload.
        .task(id: list.pages.isLoading ? 0 : list.rows?.count ?? 0) { await list.loadMore() }
        // Somebody who adds files wants to see that they are on their way.
        .onChange(of: waiting.count) { if $1 > $0 { list.goToTop() } }
    }

    // MARK: - A file

    private func cell(_ form: ListForm) -> (Attachment, ListSight) -> FileCell {
        let card = CardSize(layout, scale: scale)
        let (selection, busy) = (list.selection, acts.busy)
        return { [canWrite = workspace.canWrite] file, sight in
            FileCell(
                file: file, kind: form.kind, card: card,
                groups: file.actions(others: file.owners, canWrite: canWrite), isBusy: busy.contains(file.id),
                isSelected: selection.mark(of: file.id), sight: sight,
                open: { if selection.isActive { selection.toggle(file.id) } else { show(file) } },
                act: { act($0, file) },
                nearEnd: { if list.pages.tail.contains(file.id) { Task { await list.loadMore() } } }
            )
        }
    }

    private func act(_ action: FileAction, _ file: Attachment) {
        switch action {
        case .open(let owner): if let route = owner.route { open(route) }
        case .select: withAnimation { list.selection.begin(with: file.id) }
        default: acts.begin(action, with: file)
        }
    }

    /// The viewer has all files that are loaded.
    private func show(_ file: Attachment) {
        guard let rows = list.rows, let start = rows.firstIndex(where: { $0.id == file.id }) else { return }
        workspace.items.sources.current = .list(file.id)
        open(.viewer(files: rows, start: start, item: nil))
    }

    // MARK: - Around the files

    /// The photos and documents that are not on the server yet. A backup has a page of its own.
    private var waiting: [Upload] { (uploads?.files(in: workspace) ?? []).filter { !$0.target.isBackup } }

    @ViewBuilder private func top(_ form: ListForm) -> some View {
        if !waiting.isEmpty {
            PageSection { UploadsRow(waiting) }.padding(.horizontal, BarSize.margin).padding(.vertical, 8)
        }
        if !list.isFiltered, list.isNarrowed || list.rows?.isEmpty != true || list.pages.isLoading {
            FileFilterRow(list: list, chooseTags: chooseTags)
        }
        if let failure = list.pages.failure {
            FailureRow(failure) { workspace.reload() }
        } else if list.rows == nil {
            FileSkeleton(form: form, card: CardSize(layout, scale: scale)).padding(.horizontal, BarSize.margin)
        } else if list.rows?.isEmpty == true, !list.pages.isLoading {
            EmptyState(Text(list.isNarrowed ? .Uploads.noGroupFiles : .Item.noFiles), symbol: "folder")
                .padding(.vertical, 24)
        }
    }

    @ViewBuilder private var bottom: some View {
        if let failure = list.pages.nextFailure {
            FailureRow(failure) { Task { await list.loadMore() } }
        } else if list.pages.hasMore {
            ProgressLine()
        }
    }
}

/// Loads the files, and loads them again when the question changes or the server may have something new. What fails
/// without a network comes back with it.
private struct FileListLoading: ViewModifier {
    let list: FileList
    let workspace: Workspace

    func body(content: Content) -> some View {
        let request = FileList.Request(query: list.query, version: workspace.version)
        content
            .task(id: request) {
                await list.load(request)
                // Without a network this can be so fast that no view sees the failure change.
                missed(list.pages.failure)
            }
            .task(id: workspace.version) { await list.loadTags() }
            .onChange(of: list.pages.nextFailure) { missed($1) }
    }

    private func missed(_ failure: Failure?) {
        if let failure { workspace.missed(failure) }
    }
}

/// Stands in for the files until the first ones are there.
private struct FileSkeleton: View {
    let form: ListForm
    let card: CardSize

    var body: some View {
        LazyVGrid(columns: GridSize.columns(form.columns), spacing: form.kind == .rows ? 0 : GridSize.gap) {
            ForEach(0..<(form.kind == .rows ? 8 : 4 * form.columns), id: \.self) { _ in
                switch form.kind {
                case .rows:
                    HStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 13).fill(.fill.tertiary).frame(width: 56, height: 56)
                        texts
                    }
                    .padding(.horizontal, 16)
                    .frame(height: ItemRow.height)
                case .cards:
                    HStack(spacing: 14) {
                        Rectangle().fill(.fill.tertiary).frame(width: card.photo)
                        texts
                    }
                    .frame(height: card.height)
                    .background(Color.brandSurface)
                    .clipShape(.rect(cornerRadius: 18))
                case .tiles:
                    VStack(alignment: .leading, spacing: 6) {
                        Color.brandSurface.aspectRatio(1, contentMode: .fit).clipShape(.rect(cornerRadius: 14))
                        texts
                    }
                }
            }
        }
        .background(form.kind == .rows ? Color.brandSurface : .clear, in: .rect(cornerRadius: 26))
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading")
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "Name of a file").font(form.kind == .tiles ? .subheadline : .body)
            Text(verbatim: "Something").font(.footnote)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
