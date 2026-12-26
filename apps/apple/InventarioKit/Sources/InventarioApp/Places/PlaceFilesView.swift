import InventarioCore
import SwiftUI

/// The photos, plans and papers of a place.
struct PlaceFilesView: View {
    @Environment(\.open) private var open
    @Environment(\.frameLayout) private var layout
    @Environment(Uploads.self) private var uploads: Uploads?
    @Environment(Banners.self) private var banners: Banners?
    @Bindable var files: PlaceFiles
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
        .background(Color.brandBackground, ignoresSafeAreaEdges: .all)
        .refreshable {
            workspace.reload()
            await files.finish(workspace.version)
        }
        .task(id: workspace.version) { await files.load(workspace.version) }
        .alert(
            Text(.Viewer.unlinkFile), isPresented: Binding { files.unwanted != nil } set: { _ in files.unwanted = nil },
            presenting: files.unwanted
        ) { file in
            Button(.Viewer.unlinkFile, role: .destructive) { files.remove(file, banners: banners) }
                .accessibilityIdentifier("confirm-unlink")
            Button(.Common.cancel, role: .cancel) {}
        } message: { _ in
            Text(.Places.unlinkPlaceFileConfirmation)
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label { Text(.Item.noFiles) } icon: { Image(systemName: "doc.on.doc").foregroundStyle(.tint) }
        } description: {
            if workspace.canWrite { Text(.Places.noPlaceFilesHint).foregroundStyle(.brandMuted) }
        } actions: {
            if workspace.canWrite {
                AttachMenu(attaching: attaching) { Label(.Places.addFiles, systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(.brandOnAccent)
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
                    .contextMenu {
                        Button(.Items.openItem, systemImage: "arrow.up.forward.square") { show(file) }
                        if workspace.canWrite {
                            Section {
                                Button(.Viewer.unlinkFile, systemImage: "minus.circle", role: .destructive) {
                                    files.unwanted = file
                                }
                            }
                        }
                    }
                    .onAppear { if files.isNearEnd(file.id) { Task { await files.loadMore() } } }
            }
        }
    }

    private var columns: [GridItem] {
        let width = layout.size.width - 2 * BarSize.margin
        let least: CGFloat = (width < 600 ? 108 : 156) * (layout.isLargeText ? 1.5 : 1)
        let count = max(2, GridSize.count(in: width, of: least))
        // Not every file has a line about what else it belongs to.
        return Array(repeating: GridItem(.flexible(), spacing: GridSize.gap, alignment: .top), count: count)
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

/// A file as a picture with its name, and with what else it belongs to.
struct FileTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let file: Attachment
    let others: [Attachment.Link]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { picture }
                .background(Color.brandSurface)
                .clipShape(.rect(cornerRadius: 14))
                .viewerSource(.list(file.id), corner: 14)
                .padding(.bottom, 4)
            Text(verbatim: file.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .truncationMode(.middle)
            if let first = others.first {
                HStack(spacing: 4) {
                    Image(systemName: first.symbol).imageScale(.small)
                    Text(verbatim: first.entityName).lineLimit(1)
                    if others.count > 1 { Text(verbatim: "+\(others.count - 1)").layoutPriority(1) }
                }
                .font(.footnote)
                .foregroundStyle(.tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityIdentifier("file-tile")
    }

    @ViewBuilder private var picture: some View {
        if file.isPhoto {
            PreviewImage(file, size: .tile)
        } else {
            VStack(spacing: 6) {
                Image(systemName: file.symbol).font(.system(size: 34)).foregroundStyle(.tint)
                Text(verbatim: file.kindText).font(.footnote.weight(.semibold)).foregroundStyle(.brandMuted)
                    .lineLimit(1)
            }
            .padding(8)
        }
    }

    private var spoken: String {
        ([file.title, file.kindText] + others.map(\.entityName)).joined(separator: ", ")
    }
}
