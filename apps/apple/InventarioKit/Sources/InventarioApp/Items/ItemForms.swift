import InventarioCore
import SwiftUI

/// How a person wants to see items. The device keeps one choice for all lists.
enum ListShape: String {
    /// Rows, or cards on a wide window.
    case list
    case tiles

    /// The name of the setting on the device.
    static let key = "items.shape"
}

/// The items under each other. `top` and `bottom` are around them and move with them, as wide as the list.
struct ItemRows<Top: View, Bottom: View>: View {
    @Environment(\.openItem) private var opened
    @State private var made = Once<ListSight>()
    @State private var scroll = RowScroll()
    let list: ItemList
    let form: ListForm
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom
    let cell: (ListedItem, ListSight) -> ItemCell

    private static var start: String { "start" }

    var body: some View {
        let sight = made.value { ListSight(form) }
        ScrollViewReader { reader in
            List {
                Section {
                    // One row that is always there, so that there is something to scroll to.
                    VStack(spacing: 0) { top }
                        .frame(maxWidth: .infinity, minHeight: 1)
                        .id(Self.start)
                }
                .modifier(PlainSection())
                Section {
                    ForEach(list.catalog.rows ?? []) { row($0, sight) }
                }
                Section {
                    VStack(spacing: 0) { bottom }.frame(maxWidth: .infinity, minHeight: 1)
                }
                .modifier(PlainSection())
            }
            .environment(\.defaultMinListRowHeight, 1)
            .modifier(RowScrollPlace(scroll: scroll))
            .onAppear {
                // A list that another page has covered is still at its place.
                guard list.place.sight !== sight else { return }
                if #unavailable(iOS 27) { sight.firstRow = { [scroll] in scroll.firstRow } }
                let beginning = list.place.beginning(of: form, in: list.catalog.rows ?? [], opened: opened)
                if case .item(let id) = beginning { scroll.show(id, of: list.catalog, in: reader) }
                list.place.settle(sight, at: beginning)
                sight.askAgain()
            }
            .modifier(FreePlace(place: list.place))
            .onChange(of: list.beginnings) { reader.scrollTo(Self.start, anchor: .top) }
            .onChange(of: list.returns) { withAnimation { reader.scrollTo(Self.start, anchor: .top) } }
            .onChange(of: list.catalog.query) {
                if let item = list.takeAwaited() { scroll.show(item, of: list.catalog, in: reader) }
            }
        }
    }

    private func row(_ item: ListedItem, _ sight: ListSight) -> some View {
        let cell = cell(item, sight)
        return cell
            .equatable()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if cell.canWrite {
                    Button(.Items.moveToTrash, systemImage: "trash") { cell.act(.trash) }.tint(.brandDanger)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(cell.look.isOpen ? Color.accentColor.opacity(0.15) : Color.brandSurface)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 86 }
    }
}

/// Draws a cell again only when it is not equal to the last one. `equatable()` does nothing for a view that is directly
/// in a `ForEach`, so it needs this view around it. The modifiers of a row do the same.
private struct CalmCell: View {
    let cell: ItemCell

    var body: some View { cell.equatable() }
}

/// Lets a list go from the item that it holds when the person scrolls.
private struct FreePlace: ViewModifier {
    let place: ListPlace

    func body(content: Content) -> some View {
        content.onScrollPhaseChange { _, phase in if phase != .idle { place.hold(nil) } }
    }
}

/// A section without the looks of one, as wide as the list.
private struct PlainSection: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listSectionMargins(.horizontal, 0)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listSectionSpacing(0)
    }
}

/// The items as cards or as tiles.
struct ItemGrid<Top: View, Bottom: View>: View {
    @Environment(\.openItem) private var opened
    @State private var made = Once<ListSight>()
    @State private var beginning: ListPlace.Beginning
    @State private var position: ScrollPosition
    let list: ItemList
    let form: ListForm
    let top: Top
    let bottom: Bottom
    let cell: (ListedItem, ListSight) -> ItemCell

    init(
        list: ItemList, form: ListForm, opened: ListedItem.ID?, cell: @escaping (ListedItem, ListSight) -> ItemCell,
        @ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom
    ) {
        self.list = list
        self.form = form
        self.cell = cell
        self.top = top()
        self.bottom = bottom()
        // The first picture is at the right place already.
        let beginning = list.place.beginning(of: form, in: list.catalog.rows ?? [], opened: opened)
        let position = switch beginning {
        case .top: ScrollPosition(idType: ListedItem.ID.self)
        case .item(let id): ScrollPosition(id: id, anchor: .top)
        case .offset(let offset, _): ScrollPosition(idType: ListedItem.ID.self, y: offset)
        }
        _beginning = State(initialValue: beginning)
        _position = State(initialValue: position)
    }

    var body: some View {
        let sight = made.value { ListSight(form) }
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) { top }.onGeometryChange(for: CGFloat.self, of: \.size.height) { sight.head = $0 }
                LazyVGrid(columns: GridSize.columns(form.columns), spacing: GridSize.gap) {
                    ForEach(list.catalog.rows ?? []) { CalmCell(cell: cell($0, sight)) }
                }
                .scrollTargetLayout()
                .padding(.horizontal, BarSize.margin)
                bottom
            }
        }
        // iOS 26 does not scroll to an item that is the position already. It only keeps the item in sight, and without
        // this anchor the item goes down to the lower edge while the tiles grow.
        .scrollPosition($position, anchor: .top)
        .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { sight.offset = $1 - sight.head }
        .onAppear {
            list.place.settle(sight, at: beginning)
            sight.askAgain()
        }
        .modifier(FreePlace(place: list.place))
        .onChange(of: form) {
            sight.form = form
            stay(sight)
        }
        // The new width of a window and the form for it come one after the other, in either order. Cards keep their
        // height in another width.
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { _ in if form.kind == .tiles { stay(sight) } }
        .onChange(of: list.beginnings) { position.scrollTo(edge: .top) }
        .onChange(of: list.returns) { withAnimation { position.scrollTo(edge: .top) } }
        .onChange(of: list.catalog.query) {
            if let item = list.takeAwaited() { position.scrollTo(id: item, anchor: .top) }
        }
    }

    /// Tiles of another size are above the ones in sight now, and the scroll view does not follow them.
    private func stay(_ sight: ListSight) {
        // Before it appears, the grid has no place yet.
        guard list.place.sight === sight else { return }
        if let item = list.place.hold(in: list.catalog.rows ?? []) { position.scrollTo(id: item, anchor: .top) }
        sight.askAgain()
    }
}

enum GridSize {
    static let gap: CGFloat = 10

    static func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gap), count: count)
    }

    /// How many items of a least width fit next to each other.
    static func count(in width: CGFloat, of least: CGFloat) -> Int {
        max(1, Int((width + gap) / (least + gap)))
    }
}
