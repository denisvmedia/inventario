import SwiftUI

/// How far a list has scrolled. Only the views around the list read it, so the list does not change in each frame.
@Observable
final class ScrollOffset {
    private(set) var value: CGFloat = 0
    /// How far the rows are in sight above the place that the field has at the top of the list. It changes in steps.
    private(set) var room: CGFloat = 0
    @ObservationIgnored private var pause: Task<Void, Never>?

    func move(to new: CGFloat, height: CGFloat) {
        guard pause == nil else { return }
        value = new
        let step = height / 3
        let new = (min(max(new, 0), height) / step).rounded(.down) * step
        if new != room { room = new }
    }

    /// A list that takes the place of another one calls this when it begins at its top. SwiftUI does not tell the first
    /// offset of a new list, and of the ones that follow while it gets its rows it can leave out the last. So for a
    /// moment the header stays at the top, whatever SwiftUI says.
    func reset() {
        (value, room) = (0, 0)
        pause?.cancel()
        pause = Task {
            guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
            pause = nil
        }
    }

    /// The list is about to move, so each offset counts again.
    func resume() {
        pause?.cancel()
        pause = nil
    }
}

extension EnvironmentValues {
    /// Where the header of the list is.
    @Entry var scrollOffset: ScrollOffset?
}

/// Lets VoiceOver find the rows up to the field, which moves with them.
private struct BelowHeader: ViewModifier {
    let offset: ScrollOffset
    let isSearching: Bool

    func body(content: Content) -> some View { content.modifier(BelowBar(room: isSearching ? 0 : offset.room)) }
}

/// The root of a tab on an iPhone and in a narrow window.
struct NarrowListRoot<Content: View>: View {
    @ScaledMetric(relativeTo: .largeTitle) private var titleLine: CGFloat = 42
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = ScrollOffset()
    let title: Text
    let search: ListSearch
    let isSearching: FocusState<Bool>.Binding
    let filter: ListFilter?
    let pinned: AnyView?
    /// The selection that somebody makes right now.
    let selection: Selection?
    let content: Content

    var body: some View {
        content
            .modifier(BelowHeader(offset: offset, isSearching: isSearching.wrappedValue))
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: isSearching.wrappedValue ? 0 : room).accessibilityHidden(true)
            }
            .onScrollGeometryChange(for: CGFloat.self) { [way] in
                min($0.contentOffset.y + $0.contentInsets.top, way)
            } action: { [room] _, new in
                offset.move(to: new, height: room)
            }
            .environment(\.scrollOffset, offset)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    // They leave during a search. After a time as hidden ones, each would have the frame of both for
                    // VoiceOver, and a tap would go between them.
                    if let selection {
                        SelectionHead(selection: selection).transition(.opacity)
                    } else if isSearching.wrappedValue {
                        Color.clear.frame(height: BarSize.row).accessibilityHidden(true)
                    } else {
                        TopButtons(filter: filter) { Spacer() }.transition(.opacity)
                    }
                    // The row itself is in the header, which moves.
                    if pinned != nil { Color.clear.modifier(ChipRowHeight()).accessibilityHidden(true) }
                }
            }
            .overlay(alignment: .top) {
                CollapsingHeader(
                    title: title, search: search, isSearching: isSearching, pinned: pinned,
                    isSelecting: selection != nil, offset: offset, titleHeight: titleHeight, way: way,
                    trailing: trailing
                )
            }
            .animation(reduceMotion ? nil : .snappy, value: isSearching.wrappedValue)
            .animation(reduceMotion ? nil : .default, value: selection == nil)
    }

    /// The title, its reserved space and the distance it moves use the same scaled line height.
    private var titleHeight: CGFloat { max(44, titleLine) }
    /// The height of the title and the field.
    private var room: CGFloat { titleHeight + BarSize.button + 8 }
    /// How far the field moves until it is in the row of the buttons.
    private var way: CGFloat { BarSize.row + titleHeight + 4 }
    /// The width of the buttons.
    private var trailing: CGFloat { (filter == nil ? 1 : 2) * (BarSize.button + BarSize.spacing) }
}

/// The title and the field, which move with the list until the field is in the row of the buttons.
private struct CollapsingHeader: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: Text
    let search: ListSearch
    let isSearching: FocusState<Bool>.Binding
    let pinned: AnyView?
    /// Somebody who selects rows has another row at the top. The title and the field stay where they are, so that the
    /// rows do not move away from the finger.
    let isSelecting: Bool
    let offset: ScrollOffset
    let titleHeight: CGFloat
    let way: CGFloat
    let trailing: CGFloat

    var body: some View {
        let moved = isSearching.wrappedValue ? way : min(offset.value, way)
        // 1 when the field is next to the buttons. With less motion it makes room for them in one step.
        let last = min(max((moved - way + BarSize.button) / BarSize.button, 0), 1)
        let near = reduceMotion ? last.rounded(.up) : last
        VStack(alignment: .leading, spacing: 4) {
            title
                .font(.pageTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: titleHeight)
                .opacity(1 - Double(moved / titleHeight))
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(isSearching.wrappedValue)
                .padding(.horizontal, BarSize.margin)
            HStack(spacing: BarSize.spacing) {
                SearchField(search: search, focus: isSearching, floating: near)
                if isSearching.wrappedValue { closeButton }
            }
            .padding(.horizontal, BarSize.margin)
            .padding(.trailing, isSearching.wrappedValue ? 0 : near * trailing)
            .disabled(isSelecting)
            // The row of the selection is where the field would go.
            .opacity(isSelecting ? 0.5 * max(1 - Double(moved / (way - BarSize.button)), 0) : 1)
            .accessibilityHidden(isSelecting)
            pinned
        }
        .offset(y: BarSize.row - moved)
    }

    /// Ends the search, also the one that has found something.
    private var closeButton: some View {
        Button {
            search.text = ""
            isSearching.wrappedValue = false
        } label: {
            Label { Text(.Common.close) } icon: { Image(systemName: "xmark") }
                .labelStyle(.iconOnly)
                .barSymbol()
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityIdentifier("end-search")
        .transition(.scale.combined(with: .opacity))
    }
}

/// The root of a tab in a wide window. The name of the inventory and the account button are not in here, but in
/// `TabStack` or in the sidebar, because every page has them at the same place.
struct WideRoot<Content: View>: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.topRow) private var topRow
    let title: Text
    /// Nil for a root without a search.
    let field: SearchField?
    let filter: ListFilter?
    var add: AnyView?
    /// A row that stays in sight.
    let pinned: AnyView?
    /// The selection that somebody makes right now.
    let selection: Selection?
    let content: Content

    var body: some View {
        content
            .modifier(BelowBar())
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Group {
                        if !layout.hasTabsOnTop { top }
                        if hasHead { head.padding(.bottom, pinned == nil ? 8 : 2) }
                    }
                    .padding(.horizontal, BarSize.margin)
                    pinned
                }
            }
            .overlay(alignment: .top) {
                // The tabs are in the middle of this row, above the safe area.
                if layout.hasTabsOnTop {
                    top.padding(.horizontal, BarSize.margin).offset(y: layout.windowTop - layout.top)
                }
            }
            .onChange(of: selection == nil, initial: true) { topRow?.isSelecting = selection != nil }
    }

    /// The title is below the tabs when the window is too narrow for the field next to them. In a wider one the tab
    /// says it, and the room belongs to the content. Without tabs it is in the top row.
    private var hasHead: Bool { layout.hasTabsOnTop && !layout.hasRoomOnTop || layout.isLargeText && selection == nil }

    private var top: some View {
        HStack(spacing: BarSize.spacing) {
            if !layout.hasTabsOnTop, !layout.isLargeText { name }
            Spacer()
            if let selection {
                // The name of the inventory stays at the other edge, because the person is about to change it.
                if layout.hasRoomOnTop { SelectionCount(selection: selection) }
                EndSelectionButton(selection: selection)
            } else {
                if layout.hasRoomOnTop, let field { field.floated.frame(width: layout.fieldWidth) }
                GlassEffectContainer {
                    HStack(spacing: BarSize.spacing) {
                        if let filter { FilterButton(filter: filter) }
                        if let add { add.menuStyle(.button) }
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
                // The account button is in the row with the tabs, too.
                .padding(.trailing, layout.hasTabsOnTop ? BarSize.button + BarSize.spacing : 0)
            }
        }
        .frame(height: BarSize.button)
        .frame(height: BarSize.row, alignment: .top)
    }

    /// It keeps its height while somebody selects rows, so that they do not move away from the finger.
    @ViewBuilder private var head: some View {
        if layout.isLargeText, selection == nil {
            VStack(alignment: .leading, spacing: 8) {
                name
                if !layout.hasRoomOnTop { field }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 16) {
                if let selection { SelectionCount(selection: selection) } else { name }
                field.disabled(selection != nil).opacity(selection == nil ? 1 : 0.5)
            }
            .frame(maxWidth: .infinity, minHeight: BarSize.button, alignment: .leading)
        }
    }

    private var name: some View {
        title
            .font(.title.bold())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}
