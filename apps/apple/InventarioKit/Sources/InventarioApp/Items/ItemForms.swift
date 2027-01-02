import InventarioCore
import SwiftUI

/// How a person wants to see the rows of a list.
enum ListShape: String {
    /// Rows, or cards on an iPhone on its side.
    case list
    case tiles

    /// The names of the settings on the device.
    static let key = "items.shape"
    static let keyInWideWindow = "items.shape.wide"
    static let keyOfFiles = "files.shape"
    static let keyOfFilesInWideWindow = "files.shape.wide"
}

/// The choice between rows and tiles. The device keeps one for all lists of items and one for the files. A wide window
/// has room for large tiles and begins with them, so it has choices of its own.
@propertyWrapper
struct ChosenShape: DynamicProperty {
    enum Subject {
        case items, files
    }

    @Environment(\.frameLayout) private var layout
    @Environment(VisitSettings.self) private var visit: VisitSettings?
    @AppStorage private var narrow: ListShape
    @AppStorage private var wide: ListShape
    private let subject: Subject

    init(_ subject: Subject) {
        self.subject = subject
        switch subject {
        case .items:
            _narrow = AppStorage(wrappedValue: .list, ListShape.key)
            _wide = AppStorage(wrappedValue: .tiles, ListShape.keyInWideWindow)
        case .files:
            _narrow = AppStorage(wrappedValue: .tiles, ListShape.keyOfFiles)
            _wide = AppStorage(wrappedValue: .tiles, ListShape.keyOfFilesInWideWindow)
        }
    }

    var wrappedValue: ListShape {
        get {
            if let visit { return visit[subject, isWide: layout.isWide] }
            return layout.isWide ? wide : narrow
        }
        nonmutating set {
            if let visit {
                visit[subject, isWide: layout.isWide] = newValue
            } else if layout.isWide {
                wide = newValue
            } else {
                narrow = newValue
            }
        }
    }

    var projectedValue: Binding<ListShape> { Binding { wrappedValue } set: { wrappedValue = $0 } }
}

/// What the views of a list have to know about it, whatever is in its rows.
protocol PlacedList: AnyObject {
    associatedtype Row: Identifiable<String>
    associatedtype Query: Equatable

    /// Nil before the first answer.
    var rows: [Row]? { get }
    /// The same rows in the groups that the list shows.
    var groups: [ListGroup<Row>]? { get }
    /// Whether these groups have headings.
    var isInGroups: Bool { get }
    /// The rows as they were before the groups came or went.
    var rowsInOtherOrder: [Row]? { get }
    /// What the rows are the answer to.
    var answered: Query? { get }
    var place: ListPlace { get }
    /// Goes up when the list has to begin at its top, because it looks for something else.
    var beginnings: Int { get }
    /// Goes up when the person asks for the top.
    var returns: Int { get }
}

extension PlacedList {
    var groups: [ListGroup<Row>]? { rows.map { [ListGroup(place: nil, rows: $0)] } }
    var isInGroups: Bool { false }
    var rowsInOtherOrder: [Row]? { rows }

    /// The item that has to come into sight now that the first rows are there.
    func takeAwaited() -> String? {
        defer { place.awaited = nil }
        guard let item = place.awaited, rows?.contains(where: { $0.id == item }) == true else { return nil }
        place.hold(item)
        return item
    }
}

/// The items of a list under each other. `top` and `bottom` are around them and move with them, as wide as the list.
struct ListRows<Model: PlacedList, Cell: View & Equatable, Line: View, Top: View, Bottom: View, Head: View>: View {
    @Environment(\.scrollOffset) private var header
    @State private var made = Once<ListSight>()
    @State private var scroll = RowScroll()
    @State private var marked: Set<String> = []
    let list: Model
    let form: ListForm
    /// The selected items, for a list with a selection.
    var selection: Binding<Set<String>>?
    @ViewBuilder let top: Top
    @ViewBuilder let bottom: Bottom
    let cell: (Model.Row, ListSight) -> Cell
    /// Gives a cell what its row in a `List` needs, such as a color and swipe actions. It draws the cell with
    /// `equatable()`.
    let line: (Cell) -> Line
    /// What stands above a group.
    let head: (GroupPlace, Int) -> Head

    private static var start: String { "start" }

    var body: some View {
        let sight = made.value { ListSight(form) }
        ScrollViewReader { reader in
            List(selection: selection == nil ? nil : $marked) {
                Section {
                    // One row that is always there, so that there is something to scroll to.
                    VStack(spacing: 0) { top }
                        .frame(maxWidth: .infinity, minHeight: 1)
                        .id(Self.start)
                }
                .modifier(PlainSection())
                ForEach(list.groups ?? []) { group in
                    Section {
                        ForEach(group.rows) { line(cell($0, sight)).listRowInsets(EdgeInsets()) }
                    } header: {
                        if let place = group.place { head(place, group.rows.count) }
                    }
                }
                Section {
                    VStack(spacing: 0) { bottom }.frame(maxWidth: .infinity, minHeight: 1)
                }
                .modifier(PlainSection())
            }
            // The first update in edit mode can still carry the previous, empty
            // selection. Let List finish that update before reflecting a menu choice.
            .onChange(of: selection?.wrappedValue, initial: true) { marked = selection?.wrappedValue ?? [] }
            .onChange(of: marked) { old, new in
                guard let selection, selection.wrappedValue == old else { return }
                selection.wrappedValue = new
            }
            .environment(\.defaultMinListRowHeight, 1)
            .modifier(RowScrollPlace(scroll: scroll))
            .onAppear {
                // A list that another page has covered is still at its place.
                guard list.place.sight !== sight else { return }
                if #unavailable(iOS 27) { sight.firstRow = { [scroll] in scroll.firstRow } }
                let beginning = list.place.beginning(in: list.rows ?? [])
                if case .item(let id) = beginning { show(id, in: reader) }
                if beginning == .top { header?.reset() }
                list.place.settle(sight, at: beginning)
                sight.askAgain()
            }
            .modifier(FreePlace(place: list.place))
            .onChange(of: list.beginnings) { reader.scrollTo(Self.start, anchor: .top) }
            .onChange(of: list.returns) { withAnimation { reader.scrollTo(Self.start, anchor: .top) } }
            .onChange(of: list.answered) {
                guard let item = list.takeAwaited() else { return }
                header?.resume()
                show(item, in: reader)
            }
            // The rows get another order. The first one in sight stays there.
            .onChange(of: list.isInGroups) {
                if let item = list.place.hold(in: list.rowsInOtherOrder ?? []) { show(item, in: reader) }
            }
        }
    }

    private func show(_ item: String, in reader: ScrollViewProxy) {
        scroll.show(item, in: reader) { [list] in list.rows?.contains { $0.id == item } == true }
    }
}

/// Draws a cell again only when it is not equal to the last one. `equatable()` does nothing for a view that is directly
/// in a `ForEach`, so it needs this view around it. The modifiers of a row do the same.
private struct CalmCell<Cell: View & Equatable>: View {
    let cell: Cell

    var body: some View { cell.equatable() }
}

/// Lets a list go from the item that it holds when the person scrolls.
private struct FreePlace: ViewModifier {
    @Environment(\.scrollOffset) private var header
    let place: ListPlace

    func body(content: Content) -> some View {
        content.onScrollPhaseChange { _, phase in
            guard phase != .idle else { return }
            place.hold(nil)
            header?.resume()
        }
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
            .selectionDisabled()
    }
}

/// The items of a list as cards or as tiles.
struct ListGrid<Model: PlacedList, Cell: View & Equatable, Top: View, Bottom: View, Head: View>: View {
    @Environment(\.scrollOffset) private var header
    @State private var made = Once<ListSight>()
    @State private var beginning: ListPlace.Beginning
    @State private var position: ScrollPosition
    /// Whether the rows are not yet those that the list looks for.
    @State private var isBeginning = false
    let list: Model
    let form: ListForm
    let top: Top
    let bottom: Bottom
    let cell: (Model.Row, ListSight) -> Cell
    /// What stands above a group.
    let head: (GroupPlace, Int) -> Head

    init(
        list: Model, form: ListForm, cell: @escaping (Model.Row, ListSight) -> Cell,
        @ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom,
        @ViewBuilder head: @escaping (GroupPlace, Int) -> Head = { _, _ in EmptyView() }
    ) {
        self.list = list
        self.form = form
        self.cell = cell
        self.top = top()
        self.bottom = bottom()
        self.head = head
        // The first picture is at the right place already.
        let beginning = list.place.beginning(in: list.rows ?? [])
        let position = switch beginning {
        case .top: ScrollPosition(idType: String.self)
        case .item(let id): ScrollPosition(id: id, anchor: .top)
        }
        _beginning = State(initialValue: beginning)
        _position = State(initialValue: position)
    }

    var body: some View {
        let sight = made.value { ListSight(form) }
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 0) { top }
                // Not every item of a line has the same texts.
                LazyVGrid(
                    columns: GridSize.columns(form.columns, gap: form.gap, alignment: .top), spacing: form.gap
                ) {
                    ForEach(list.groups ?? []) { group in
                        if let place = group.place {
                            Section {
                                ForEach(group.rows) { CalmCell(cell: cell($0, sight)) }
                            } header: {
                                head(place, group.rows.count).padding(.top, 10)
                            }
                        } else {
                            ForEach(group.rows) { CalmCell(cell: cell($0, sight)) }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, BarSize.margin)
                bottom
            }
            .background { StraightScroll() }
        }
        // iOS 26 does not scroll to an item that is the position already. It only keeps the item in sight, and without
        // this anchor the item goes down to the lower edge while the tiles grow.
        .scrollPosition($position, anchor: .top)
        .onAppear {
            // Not for a list that another page has covered.
            if beginning == .top, list.place.sight !== sight { header?.reset() }
            list.place.settle(sight, at: beginning)
            sight.askAgain()
        }
        .modifier(FreePlace(place: list.place))
        // The new width of a window and the form for it come one after the other, in either order. Cards keep their
        // height in another width.
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { _ in if form.kind != .cards { stay(sight) } }
        .onChange(of: list.beginnings) {
            isBeginning = true
            position.scrollTo(edge: .top)
        }
        .onChange(of: list.returns) { withAnimation { position.scrollTo(edge: .top) } }
        .onChange(of: list.answered) {
            if let item = list.takeAwaited() {
                header?.resume()
                position.scrollTo(id: item, anchor: .top)
            } else if isBeginning {
                // With other rows SwiftUI puts the first item to the top, and what is above the items is out of sight.
                position.scrollTo(edge: .top)
            }
            isBeginning = false
        }
        // The tiles get another order. The first one in sight stays there.
        .onChange(of: list.isInGroups) { stay(sight, among: list.rowsInOtherOrder) }
    }

    /// Tiles of another size are above the ones in sight now, and the scroll view does not follow them.
    private func stay(_ sight: ListSight, among rows: [Model.Row]? = nil) {
        // Before it appears, the grid has no place yet.
        guard list.place.sight === sight else { return }
        if let item = list.place.hold(in: rows ?? list.rows ?? []) { position.scrollTo(id: item, anchor: .top) }
        sight.askAgain()
    }
}

/// Keeps the `ScrollView` around it from moving to the side. SwiftUI moves the items there by their margin when it
/// scrolls to the top and the items change. It does not tell that, and a `ScrollPosition` for the side would forget the
/// item at the top. So this looks at the view of the system.
private struct StraightScroll: UIViewRepresentable {
    func makeUIView(context: Context) -> Watch {
        let view = Watch()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Watch, context: Context) {}

    final class Watch: UIView {
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view: UIView? = window == nil ? nil : self
            while let next = view, !(next is UIScrollView) { view = next.superview }
            observation = (view as? UIScrollView)?.observe(\.contentOffset) { scroll, _ in
                MainActor.assumeIsolated {
                    let rest = -scroll.adjustedContentInset.left
                    // The system rounds an offset to pixels, and this runs again for its own change.
                    if abs(scroll.contentOffset.x - rest) > 1 { scroll.contentOffset.x = rest }
                }
            }
        }
    }
}

nonisolated enum GridSize {
    static let gap: CGFloat = 10
    /// Between the large tiles of a wide window.
    static let wideGap: CGFloat = 14

    static func columns(_ count: Int, gap: CGFloat = gap, alignment: Alignment = .center) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gap, alignment: alignment), count: count)
    }

    /// How many items of a least width fit next to each other.
    static func count(in width: CGFloat, of least: CGFloat) -> Int {
        max(1, Int((width + gap) / (least + gap)))
    }
}
