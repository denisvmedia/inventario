import InventarioCore
import SwiftUI

/// The root of the tab Files: all photos and documents of the inventory.
struct FilesScreen: View {
    @Environment(\.open) private var open
    @State private var list = Once<FileList>()
    private let workspace: Workspace

    init(_ workspace: Workspace) {
        self.workspace = workspace
    }

    var body: some View {
        FileListPage(list: list.value(makeList), workspace: workspace)
    }

    private func makeList() -> FileList {
        let list = FileList(
            kept: FileList.kept(open.kept), in: workspace.inventory, service: workspace.connection
        )
        open.keep(list)
        return list
    }
}

/// The page around the files, with the search, the filters, the uploads and what a person can do with a file.
struct FileListPage: View {
    private enum Sheet: Identifiable {
        case filters, tags

        var id: Self { self }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.returns) private var returns
    @State private var sheet: Sheet?
    @State private var attaching = Attaching()
    @State private var acts: FileActs
    @State private var selectionActs: FileSelectionActs
    let list: FileList
    let workspace: Workspace

    init(list: FileList, workspace: Workspace) {
        self.list = list
        self.workspace = workspace
        _acts = State(initialValue: FileActs(in: workspace))
        _selectionActs = State(initialValue: FileSelectionActs(list, in: workspace))
    }

    var body: some View {
        ListPage(
            Text(.Shell.files), text: Binding { list.query.search } set: { text in list.change { $0.search = text } },
            // A long text would be cut off after its first word.
            prompt: Text(typeSize.isAccessibilitySize ? .Shell.files : .Uploads.searchFiles),
            filter: ListFilter(count: list.query.filterCount) { sheet = .filters },
            pinned: list.isFiltered ? AnyView(FileFilterRow(list: list) { sheet = .tags }) : nil,
            isBusy: list.pages.isLoading && list.rows != nil,
            corner: workspace.canWrite
                ? AnyView(UploadButton(attaching: attaching, isHidden: list.selection.isActive)) : nil,
            selection: list.selection
        ) {
            FileListContent(list: list, acts: acts, workspace: workspace) { sheet = .tags }
        }
        .attaches(attaching, to: workspace.target(nil), in: workspace)
        .modifier(FileActsLayer(acts: acts, workspace: workspace))
        .modifier(FileSelectionLayer(list: list, acts: selectionActs))
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .filters: FileFilterSheet(list: list)
            case .tags: FileTagSheet(list: list)
            }
        }
        .onChange(of: returns[.files]) { list.returnToStart() }
        // Somebody who has lost the right to write cannot do anything with a selection.
        .onChange(of: workspace.canWrite, initial: true) { if !workspace.canWrite { list.selection.end() } }
    }
}

/// Adds files that belong to nothing yet. It is where the scan button of the items is.
private struct UploadButton: View {
    let attaching: Attaching
    let isHidden: Bool

    var body: some View {
        if !isHidden {
            AttachMenu(attaching: attaching, offersExisting: false) { CornerSymbol(name: "plus") }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .circle)
                .accessibilityLabel(Text(.Files.uploadFile))
                .accessibilityShowsLargeContentViewer { Label(.Files.uploadFile, systemImage: "plus") }
                .accessibilityIdentifier("upload")
                .transition(.scale.combined(with: .opacity))
        }
    }
}
