import SwiftUI

/// How far a list has scrolled. Only the views around the list read it, so the list does not change in each frame.
@Observable
private final class ScrollOffset {
    private(set) var value: CGFloat = 0
    /// How far the rows are in sight above the place that the field has at the top of the list. It changes in steps.
    private(set) var room: CGFloat = 0

    func move(to new: CGFloat, height: CGFloat) {
        value = new
        let step = height / 3
        let new = (min(max(new, 0), height) / step).rounded(.down) * step
        if new != room { room = new }
    }
}

/// Lets VoiceOver find the rows up to the field, which moves with them.
private struct BelowHeader: ViewModifier {
    let offset: ScrollOffset
    let isSearching: Bool

    func body(content: Content) -> some View { content.modifier(BelowBar(room: isSearching ? 0 : offset.room)) }
}

/// The root of a tab on an iPhone and in a narrow window.
struct NarrowListRoot<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset = ScrollOffset()
    let title: Text
    let search: ListSearch
    let isSearching: FocusState<Bool>.Binding
    let filter: ListFilter?
    let pinned: AnyView?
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
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    // They leave during a search. After a time as hidden ones, each would have the frame of both for
                    // VoiceOver, and a tap would go between them.
                    if isSearching.wrappedValue {
                        Color.clear.frame(height: BarSize.row).accessibilityHidden(true)
                    } else {
                        TopButtons(filter: filter) { Spacer() }.transition(.opacity)
                    }
                    // The row itself is in the header, which moves.
                    if pinned != nil { Color.clear.frame(height: BarSize.chips).accessibilityHidden(true) }
                }
            }
            .overlay(alignment: .top) {
                CollapsingHeader(
                    title: title, search: search, isSearching: isSearching, pinned: pinned, offset: offset,
                    titleHeight: titleHeight, way: way, trailing: trailing
                )
            }
            .animation(reduceMotion ? nil : .snappy, value: isSearching.wrappedValue)
    }

    /// The title has one line, and its size is limited as in the bars of the system.
    private var titleHeight: CGFloat { typeSize.isAccessibilitySize ? 56 : 44 }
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
    let offset: ScrollOffset
    let titleHeight: CGFloat
    let way: CGFloat
    let trailing: CGFloat

    var body: some View {
        let moved = isSearching.wrappedValue ? way : min(offset.value, way)
        // 1 when the field is next to the buttons. With less motion it makes room for them in one step.
        let way = min(max((moved - way + BarSize.button) / BarSize.button, 0), 1)
        let near = reduceMotion ? way.rounded(.up) : way
        VStack(alignment: .leading, spacing: 4) {
            title
                .font(.pageTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

/// The root of a tab in a wide window. The buttons are not in here, but in `TabStack`, because an item next to the list
/// takes their place away.
struct WideListRoot<Content: View>: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.topRow) private var topRow
    /// Whether rows lie under the row of the tabs.
    @State private var isScrolled = false
    let title: Text
    let field: SearchField
    let filter: ListFilter?
    let pinned: AnyView?
    let content: Content

    var body: some View {
        content
            .modifier(BelowBar())
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Group {
                        if !layout.hasTabsOnTop { top }
                        if !isFieldOnTop { below.padding(.bottom, pinned == nil ? 8 : 2) }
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
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top > 8
            } action: { _, new in
                isScrolled = new
            }
            .onAppear { topRow?.isUsed = true }
            .onDisappear { topRow?.isUsed = false }
            .onChange(of: filter?.count, initial: true) { topRow?.filter = filter }
    }

    private var isFieldOnTop: Bool { layout.hasRoomOnTop && !layout.isNarrowed }

    private var top: some View {
        HStack(spacing: BarSize.spacing) {
            // Nothing keeps it readable over the pictures, and the tab has the same name.
            if layout.hasRoomOnTop {
                name.opacity(isFieldOnTop && isScrolled ? 0 : 1).animation(.default, value: isScrolled)
            }
            Spacer()
            if isFieldOnTop {
                field.floated
                    .frame(width: layout.fieldWidth)
                    .padding(.trailing, (filter == nil ? 1 : 2) * (BarSize.button + BarSize.spacing))
            }
        }
        .frame(height: BarSize.button)
        .frame(height: BarSize.row, alignment: .top)
    }

    private var below: some View {
        HStack(spacing: 16) {
            if !layout.hasRoomOnTop && !layout.isNarrowed { name }
            field
        }
    }

    private var name: some View {
        title
            .font(.title.bold())
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityAddTraits(.isHeader)
    }
}
