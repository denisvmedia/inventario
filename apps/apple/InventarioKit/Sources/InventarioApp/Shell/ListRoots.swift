import SwiftUI

/// How far a list has scrolled. Only the header reads it, so a list does not change in each frame.
@Observable
private final class ScrollOffset {
    var value: CGFloat = 0
}

/// The root of a tab on an iPhone and in a narrow window.
struct NarrowListRoot<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var isSearching: Bool
    @State private var offset = ScrollOffset()
    let title: Text
    @Binding var text: String
    let prompt: Text
    let filter: ListFilter?
    let content: Content

    var body: some View {
        content
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.clear.frame(height: isSearching ? 0 : room).accessibilityHidden(true)
            }
            .onScrollGeometryChange(for: CGFloat.self) { [way] in
                min($0.contentOffset.y + $0.contentInsets.top, way)
            } action: { _, new in
                offset.value = new
            }
            .safeAreaBar(edge: .top, spacing: 0) {
                TopButtons(filter: filter) { Spacer() }
                    .opacity(isSearching ? 0 : 1)
                    .accessibilityHidden(isSearching)
            }
            .overlay(alignment: .top) {
                CollapsingHeader(
                    title: title, text: $text, prompt: prompt, isSearching: $isSearching, offset: offset,
                    titleHeight: titleHeight, way: way, trailing: trailing
                )
            }
            .animation(.snappy, value: isSearching)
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
    let title: Text
    @Binding var text: String
    let prompt: Text
    var isSearching: FocusState<Bool>.Binding
    let offset: ScrollOffset
    let titleHeight: CGFloat
    let way: CGFloat
    let trailing: CGFloat

    var body: some View {
        let moved = isSearching.wrappedValue ? way : min(offset.value, way)
        // 1 when the field is next to the buttons.
        let near = min(max((moved - way + BarSize.button) / BarSize.button, 0), 1)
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
            HStack(spacing: BarSize.spacing) {
                SearchField(text: $text, prompt: prompt, focus: isSearching, floating: near)
                if isSearching.wrappedValue { closeButton }
            }
            .padding(.trailing, isSearching.wrappedValue ? 0 : near * trailing)
        }
        .padding(.horizontal, BarSize.margin)
        .offset(y: BarSize.row - moved)
    }

    /// Ends the search, also the one that has found something.
    private var closeButton: some View {
        Button {
            text = ""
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
    let title: Text
    @Binding var text: String
    let prompt: Text
    let filter: ListFilter?
    let content: Content

    var body: some View {
        content
            .contentMargins(.top, 0, for: .scrollContent)
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    if !layout.hasTabsOnTop { top }
                    if !isFieldOnTop { below.padding(.bottom, 8) }
                }
                .padding(.horizontal, BarSize.margin)
            }
            .overlay(alignment: .top) {
                // The tabs are in the middle of this row, above the safe area.
                if layout.hasTabsOnTop {
                    top.padding(.horizontal, BarSize.margin).offset(y: layout.windowTop - layout.top)
                }
            }
            .onAppear { topRow?.isUsed = true }
            .onDisappear { topRow?.isUsed = false }
            .onChange(of: filter?.count, initial: true) { topRow?.filter = filter }
    }

    private var isFieldOnTop: Bool { layout.hasRoomOnTop && !layout.isNarrowed }

    private var top: some View {
        HStack(spacing: BarSize.spacing) {
            if layout.hasRoomOnTop { name }
            Spacer()
            if isFieldOnTop {
                SearchField(text: $text, prompt: prompt)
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
            SearchField(text: $text, prompt: prompt)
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
