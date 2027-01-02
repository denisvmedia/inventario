import InventarioCore
import SwiftUI

/// The parts of a place below its name.
struct PlaceContent: View {
    @Environment(\.close) private var close
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.frameLayout) private var layout
    @FocusState private var isFieldFocused: Bool
    @State private var searchKey: KeyboardAction?
    @State private var isFiltering = false
    @State private var pending: PendingAction?
    @State private var edited: PlaceEdit?
    @Environment(\.open) private var open
    @Bindable var page: PlacePage
    let look: PlaceLook
    let workspace: Workspace

    var body: some View {
        part
            .modifier(BelowBar())
            .contentMargins(.top, 0, for: .scrollContent)
            .filtersBelowTitle(asInset: showsAboutInBar) { bar }
            .navigationTitle(Text(verbatim: [look.icon, look.name].filter { !$0.isBlank }.joined(separator: " ")))
            .navigationSubtitle(Text(verbatim: showsAboutInBar ? "" : look.about ?? ""))
            .toolbar { tools }
            .modifier(ItemSelectionLayer(list: page.list, workspace: workspace))
            .modifier(ItemActionLayer(pending: $pending, workspace: workspace))
            .sheet(isPresented: $isFiltering) {
                FilterSheet(list: page.list, workspace: workspace) { open(.items(query: $0.text)) }
            }
            .modifier(PlaceEditLayer(edited: $edited, workspace: workspace) { close() })
            .attaches(page.attaching, to: workspace.target(page.id, page.kind.uploads), in: workspace)
            .environment(\.newItemArea, page.list.query.area)
    }

    // MARK: - The parts

    @ViewBuilder private var part: some View {
        switch page.part {
        case .items:
            ItemListContent(list: page.list, workspace: workspace) { action, item in
                pending = PendingAction(action: action, item: item)
            } header: {
            }
        case .areas: PlaceAreas(location: page.id, workspace: workspace, edit: edit)
        case .files: PlaceFilesView(files: page.files, workspace: workspace, attaching: page.attaching)
        }
    }

    private var edit: ((PlaceEdit) -> Void)? {
        workspace.canManagePlaces ? { edited = $0 } : nil
    }

    // MARK: - Around them

    // A compact window can collapse the large subtitle even before the first
    // scroll. Keep the count and address at the requested size above the picker.
    private var showsAboutInBar: Bool { typeSize.isAccessibilitySize }

    private func subtitle(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.subheadline)
            .foregroundStyle(.brandMuted)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .dynamicTypeSize(typeSize)
            .accessibilityIdentifier("place-about")
            .accessibilityShowsLargeContentViewer { Text(verbatim: text) }
    }

    private var bar: some View {
        VStack(spacing: 0) {
            if showsAboutInBar, let about = look.about {
                subtitle(about)
                    .padding(.horizontal, BarSize.margin)
                    .padding(.bottom, 8)
            }
            if page.part == .items, page.list.selection.isActive {
                SelectionHead(selection: page.list.selection)
            } else {
                Group {
                    if page.isSearching { search } else { parts }
                }
                .padding(.horizontal, BarSize.margin)
                .padding(.bottom, 8)
                if page.part == .items, page.list.isFiltered { FilterRow(list: page.list, workspace: workspace) }
            }
        }
        // Keep the command with the bar that owns the search field. Publishing a new
        // closure around the whole list on every layout can keep focus updates running.
        .onAppear { searchKey = KeyboardAction(perform: find) }
        .onDisappear { searchKey = nil }
        .focusedSceneValue(\.searchList, page.part == .items && !page.list.selection.isActive ? searchKey : nil)
    }

    private var parts: some View {
        Picker(selection: $page.part) {
            ForEach(page.parts, id: \.self) { part in Text(part.title).tag(part) }
        } label: {
            Text(verbatim: look.name)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: layout.isWide ? ReadableWidth.widest : nil, minHeight: BarSize.button)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var find: () -> Void {
        { [page, focus = $isFieldFocused] in
            if page.isSearching { focus.wrappedValue = true } else { page.isSearching = true }
        }
    }

    private var search: some View {
        HStack(spacing: BarSize.spacing) {
            SearchField(
                search: ListSearch(
                    text: Binding { page.list.query.search } set: { text in page.list.change { $0.search = text } },
                    prompt: Text(.Items.searchIn(look.name)),
                    isBusy: page.list.catalog.isLoading && page.list.catalog.rows != nil
                ), focus: $isFieldFocused
            )
            Button(action: page.endSearch) {
                Label { Text(.Common.close) } icon: { Image(systemName: "xmark") }
                    .labelStyle(.iconOnly)
                    .barSymbol()
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityIdentifier("end-search")
        }
        // iOS 26 forgets a focus that comes before its field. A search from an earlier start needs no keyboard.
        .onAppear { if page.list.query.search.isEmpty { isFieldFocused = true } }
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        // The system would cut off a long name. This one gets smaller first.
        ToolbarItem(placement: .largeTitle) {
            HStack(spacing: 8) {
                if !look.icon.isBlank { PlaceIcon(look.icon, size: 34) }
                Text(verbatim: look.name)
                    .font(.pageTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
            }
            // The navigation bar proposes a smaller content size than the surrounding page.
            .dynamicTypeSize(typeSize)
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityShowsLargeContentViewer { Text(verbatim: look.name) }
        }
        // The system writes the line below a large title in a very small size.
        ToolbarItem(placement: .largeSubtitle) {
            if !showsAboutInBar, let about = look.about { subtitle(about) }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            switch page.part {
            case .items:
                Button(.Items.search, systemImage: "magnifyingglass", action: find)
                    .accessibilityIdentifier("search-items")
                FilterButton(filter: ListFilter(count: page.list.filterCount) { isFiltering = true })
            case .areas:
                if let edit {
                    Button(.Places.addArea, systemImage: "plus") { edit(.newArea(location: page.id)) }
                        .accessibilityIdentifier("add-area")
                }
            case .files:
                if workspace.canWrite {
                    AttachMenu(attaching: page.attaching) { Label(.Places.addFiles, systemImage: "plus") }
                        .accessibilityIdentifier("add-files")
                }
            }
        }
        let areas = workspace.areas(in: page.id)
        // Without this there would be nothing in the menu.
        if edit != nil || page.kind == .area || !areas.isEmpty {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { actions(areas) }
        }
    }

    private func actions(_ areas: [Area]) -> some View {
        Menu {
            if page.part == .items, workspace.canWrite {
                Button(.Items.chooseSeveral, systemImage: "checkmark.circle") { page.list.selection.begin() }
            }
            if let edit {
                Button(page.kind == .area ? .Places.editArea : .Places.editLocation, systemImage: "pencil") {
                    edit(.place(page.kind, page.id))
                }
            }
            PrintLabelButton(kind: page.kind, id: page.id, areas: areas)
        } label: {
            Label(.Places.moreActions, systemImage: "ellipsis")
        }
        .accessibilityLabel(Text(.Places.actionsFor(look.name)))
        .accessibilityIdentifier("place-actions")
    }
}

extension PlacePage.Part {
    var title: LocalizedStringResource {
        switch self {
        case .items: .Shell.items
        case .areas: .Places.areas
        case .files: .Shell.files
        }
    }
}

extension PlaceKind {
    /// Where the uploads of a place go.
    var uploads: UploadTarget.Kind {
        switch self {
        case .area: .area
        case .location: .location
        }
    }
}

/// The areas of a location.
struct PlaceAreas: View {
    let location: Location.ID
    let workspace: Workspace
    let edit: ((PlaceEdit) -> Void)?

    var body: some View {
        let areas = workspace.areas(in: location)
        ScrollView {
            VStack(spacing: 0) {
                if areas.isEmpty {
                    EmptyPlaces(text: .Places.noAreas) {
                        if let edit {
                            Button(.Places.addArea, systemImage: "plus") { edit(.newArea(location: location)) }
                                .accessibilityIdentifier("add-first-area")
                        }
                    }
                } else {
                    PlaceRows(areas: areas, workspace: workspace, edit: edit)
                }
            }
            .padding(.horizontal, BarSize.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .pageBackground()
        .modifier(PlacesPull(workspace: workspace))
    }
}
