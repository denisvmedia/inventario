import InventarioCore
import SwiftUI

/// The items of a list with everything around them: the filters above, the failure, the empty text, the next page and
/// the way to the archive. `header` comes first, for a page that has more to show than its items.
struct ItemListContent<Header: View>: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.open) private var open
    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @ChosenShape(.items) private var shape
    @AppStorage(ItemList.keyOfGroups) private var isGrouped = true
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    let list: ItemList
    let workspace: Workspace
    /// Starts something with an item that needs a sheet or a question.
    let act: (ItemAction, ListedItem) -> Void
    @ViewBuilder let header: Header

    var body: some View {
        let form = ListForm(shape, in: layout, scale: scale)
        let cell = cell(form)
        Group {
            if form.kind == .rows {
                ListRows(list: list, form: form, selection: canSelect ? list.selection.ofList : nil) {
                    top(form)
                } bottom: {
                    bottom
                } cell: {
                    cell($0, $1)
                } line: {
                    line($0)
                } head: {
                    GroupHead(place: $0, count: $1, workspace: workspace).listRowInsets(EdgeInsets())
                }
                .environment(\.editMode, canSelect ? list.selection.editMode : nil)
            } else {
                ListGrid(list: list, form: form, cell: cell) { top(form) } bottom: { bottom } head: {
                    GroupHead(place: $0, count: $1, workspace: workspace)
                }
            }
        }
        .id(form)
        .onChange(of: visit?.isGrouped ?? isGrouped, initial: true) { list.isGrouped = $1 && list.canGroup }
        .scrollContentBackground(.hidden)
        .pageBackground()
        .refreshable {
            workspace.reload()
            await list.finish(workspace.version)
        }
        .focusedSceneValue(\.itemArea, list.query.area.isEmpty ? nil : list.query.area)
        .modifier(ItemListLoading(list: list, workspace: workspace))
        // The rows in sight can be near the end already, for example after a reload.
        .task(id: list.catalog.isLoading ? 0 : list.catalog.rows?.count ?? 0) { await list.loadMore() }
    }

    // MARK: - An item

    private var canSelect: Bool { workspace.canWrite && list.answered == list.query }

    private func cell(_ form: ListForm) -> (ListedItem, ListSight) -> ItemCell {
        let looks = ItemLooks(workspace, start: list.start, isGrouped: list.isInGroups)
        let activity = list.catalog.activity
        let card = CardSize(scale: scale)
        return { [canWrite = workspace.canWrite] item, sight in
            ItemCell(
                item: item, look: looks.look(of: item, activity[item.id]),
                kind: form.kind, card: card, canWrite: canWrite, isSelected: list.selection.mark(of: item.id),
                sight: sight,
                open: {
                    if list.selection.isActive {
                        list.selection.toggle(item.id)
                        return
                    }
                    workspace.items.opened = item
                    open(.item(id: item.id))
                },
                act: { action in
                    if action == .select {
                        if canSelect { withAnimation { list.selection.begin(with: item.id) } }
                    } else {
                        act(action, item)
                    }
                },
                nearEnd: { if list.catalog.tail.contains(item.id) { Task { await list.loadMore() } } }
            )
        }
    }

    private func line(_ cell: ItemCell) -> some View {
        cell
            .equatable()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if cell.canWrite, cell.isSelected == nil {
                    Button(.Items.moveToTrash, systemImage: "trash") { cell.act(.trash) }.tint(.brandDanger)
                }
            }
            .foregroundStyle(Color(.label))
            .listRowBackground(cell.isSelected == true ? Color.accentColor.opacity(0.15) : Color.brandSurface)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 86 }
    }

    // MARK: - Around the items

    @ViewBuilder private func top(_ form: ListForm) -> some View {
        header
        if !list.isFiltered, list.isNarrowed || list.catalog.rows?.isEmpty != true || list.catalog.isLoading {
            FilterRow(list: list, workspace: workspace)
        }
        if let failure = list.catalog.failure {
            FailureRow(failure) { workspace.reload() }
        } else if list.catalog.rows == nil {
            Skeleton(form: form, card: CardSize(scale: scale)).padding(.horizontal, BarSize.margin)
        } else if list.catalog.rows?.isEmpty == true, !list.catalog.isLoading {
            EmptyState(emptyText, symbol: list.start.isArchive ? "archivebox" : "shippingbox", explanation: emptyHint)
                .padding(.vertical, 24)
        }
    }

    private var emptyText: Text {
        if list.isNarrowed { return Text(.Items.noItems) }
        if list.start.isArchive { return Text(.Items.emptyArchive) }
        return Text(list.start == CatalogQuery() ? .Items.emptyInventory : .Items.noItemsHere)
    }

    /// The camera button is on the root of the tab.
    private var emptyHint: Text? {
        !list.isNarrowed && workspace.canWrite && list.start == CatalogQuery() ? Text(.Items.emptyInventoryHint) : nil
    }

    @ViewBuilder private var bottom: some View {
        if let failure = list.catalog.nextFailure {
            FailureRow(failure) { Task { await list.loadMore() } }
        } else if list.catalog.hasMore {
            ProgressLine()
        } else if let archive = list.query.archive, list.catalog.archived > 0, !list.catalog.isLoading,
            list.catalog.failure == nil {
            ArchiveRow(count: list.catalog.archived) { open(.items(query: archive.text)) }
        }
    }
}

/// Loads a list, and loads it again when its query changes or the server may have something new. What fails without a
/// network comes back with it. A filter for a place that was deleted goes away.
struct ItemListLoading: ViewModifier {
    let list: ItemList
    let workspace: Workspace

    func body(content: Content) -> some View {
        let request = ItemList.Request(query: list.query, version: workspace.version)
        content
            .task(id: Work(request: request, isGrouped: list.isGrouped)) {
                await list.load(request)
                // Without a network this can be so fast that no view sees the failure change.
                missed(list.catalog.failure)
            }
            .onChange(of: list.catalog.nextFailure) { missed($1) }
            .onChange(of: workspace.places.deleted, initial: true) { list.leave($1) }
    }

    /// A list needs all its rows for groups, so turning them on loads it again.
    private struct Work: Hashable {
        let request: ItemList.Request
        let isGrouped: Bool
    }

    private func missed(_ failure: Failure?) {
        if let failure { workspace.missed(failure) }
    }
}

@MainActor
extension ListForm {
    init(_ shape: ListShape, in layout: FrameLayout, scale: CGFloat) {
        let width = layout.size.width - 2 * BarSize.margin
        let cards = GridSize.count(in: width, of: CardSize(scale: scale).width)
        if shape == .tiles, layout.isWide {
            columns = layout.tileColumns
            kind = .squares
        } else if shape == .tiles {
            // Three on an iPhone, and never less than two.
            let least: CGFloat = (width < 600 ? 108 : 156) * (layout.isLargeText ? 1.5 : 1)
            columns = max(2, GridSize.count(in: width, of: least))
            kind = .tiles
        } else if layout.isLow, cards > 1 {
            columns = cards
            kind = .cards
        } else {
            columns = 1
            kind = .rows
        }
    }
}

/// An item in one of the three forms, with everything that a person can do with it. A new page or a new count changes
/// the list around the items in sight, and equal cells are not drawn again then.
struct ItemCell: View {
    let item: ListedItem
    let look: ItemLook
    let kind: ListForm.Kind
    let card: CardSize
    let canWrite: Bool
    var isSelected: Bool?
    let sight: ListSight
    let open: () -> Void
    let act: (ItemAction) -> Void
    let nearEnd: () -> Void

    var body: some View {
        Button(action: open) {
            switch kind {
            case .rows: ItemRow(look: look)
            case .cards: ItemCard(look: look, size: card)
            case .tiles: ItemTile(look: look)
            case .squares: ItemSquare(look: look)
            }
        }
        .buttonStyle(ItemButtonStyle(corner: kind == .rows ? 0 : TileCorner.radius))
        .keyboardRow(open: open)
        // Let List handle taps and two-finger drags on rows in edit mode.
        .allowsHitTesting(kind != .rows || isSelected == nil)
        // The cover of a card is on the leading side. The other corner belongs to its name.
        .overlay(alignment: kind == .cards ? .topLeading : .topTrailing) {
            if let isSelected, kind != .rows {
                SelectionMark(isSelected: isSelected).padding(8).allowsHitTesting(false)
            }
        }
        .contextMenu { if isSelected == nil { ItemMenu(canWrite: canWrite, open: open, act: act) } }
        .accessibilityActions {
            // VoiceOver already exposes the primary tap and the row's swipe action.
            if canWrite, isSelected == nil {
                Button(.Items.changeStatus) { act(.status) }
                Button(.Items.moveToArea) { act(.area) }
                Button(.Items.chooseSeveral) { act(.select) }
                if kind != .rows { Button(.Items.moveToTrash) { act(.trash) } }
            }
        }
        .accessibilityAddTraits(isSelected == true ? .isSelected : [])
        .accessibilityIdentifier("item")
        .background { SightMark(sight: sight, item: look.id, nearEnd: nearEnd) }
        .onDisappear { sight.leave(look.id) }
        .counted(look.id)
    }
}

/// Tells the list whether the cell around it is in sight. It is a view of its own, so a new one can report again and
/// the cell is not drawn for that.
struct SightMark: View {
    let sight: ListSight
    let item: String
    let nearEnd: () -> Void

    var body: some View {
        Color.clear
            .onScrollVisibilityChange(threshold: 0.3) { isVisible in
                if isVisible {
                    sight.enter(item)
                    nearEnd()
                } else {
                    sight.leave(item)
                }
            }
            .id(sight.round.number)
    }
}

extension ItemCell: nonisolated Equatable {
    /// The closures do the same for the same item. SwiftUI also compares away from the main actor. A comparison that is
    /// bound to it is not used there, and each cell counts as changed.
    nonisolated static func == (left: ItemCell, right: ItemCell) -> Bool {
        left.look == right.look && left.item == right.item && left.kind == right.kind && left.card == right.card
            && left.canWrite == right.canWrite && left.sight === right.sight && left.isSelected == right.isSelected
    }
}

/// The way to the items that are no longer in use, at the end of a list that leaves them out.
private struct ArchiveRow: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "archivebox").foregroundStyle(.brandMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(.Items.archiveCount(count))
                    Text(.Items.archiveHint).font(.footnote).foregroundStyle(.brandMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.brandMuted)
            }
            .padding(16)
            .background(Color.brandSurface, in: .rect(cornerRadius: 26))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("archive")
        .padding(.horizontal, BarSize.margin)
        .padding(.vertical, 12)
    }
}

/// Stands in for the items until the first ones are there.
private struct Skeleton: View {
    let form: ListForm
    let card: CardSize

    var body: some View {
        LazyVGrid(columns: GridSize.columns(form.columns, gap: form.gap), spacing: form.gap) {
            ForEach(0..<(form.kind == .rows ? 8 : 4 * form.columns), id: \.self) { _ in
                switch form.kind {
                case .rows: ItemRow(look: Self.look)
                case .cards: ItemCard(look: Self.look, size: card)
                case .tiles: ItemTile(look: Self.look)
                case .squares: ItemSquare(look: Self.look)
                }
            }
        }
        .background(form.kind == .rows ? Color.brandSurface : .clear, in: .rect(cornerRadius: 26))
        .redacted(reason: .placeholder)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { ProgressView() }
        .accessibilityIdentifier("loading")
    }

    private static let look = ItemLook(
        id: "", name: "Something with a name", place: "Somewhere", assetID: "A-0000", value: nil, marks: [], cover: nil,
        symbol: "shippingbox"
    )
}
