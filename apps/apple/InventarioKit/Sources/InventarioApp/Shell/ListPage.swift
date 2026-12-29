import InventarioCore
import SwiftUI

/// The filter button of a list.
struct ListFilter {
    /// How many filters are on.
    let count: Int
    let action: () -> Void

    init(count: Int, action: @escaping () -> Void) {
        self.count = count
        self.action = action
    }
}

/// A list with a search field that stays in sight.
///
/// On an iPhone the field is under the title. When the list scrolls, the title goes away and the field moves up into
/// the row of the filter button and the account button, so that one row is left. A page that opens from another one
/// has the bar of the system with the way back, and the field below it.
///
/// `content` is one view that scrolls, such as a `List` or a `ScrollView`. The filter button, the account button and
/// the button over the lower corner are parts of this view.
struct ListPage<Content: View>: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.depth) private var depth
    @FocusState private var isSearching: Bool
    @State private var find: KeyboardAction?
    private let title: Text
    private let search: ListSearch
    private let filter: ListFilter?
    private let pinned: AnyView?
    private let corner: AnyView?
    private let selection: Selection?
    private let content: Content

    /// `pinned` is a row that stays below the field, `ChipRowHeight` high. `isBusy` shows in the field that the list
    /// is loading while it still has its old rows. `corner` is a round button over the lower corner of a root. While
    /// somebody selects rows for `selection`, a root shows how many there are in its top row.
    /// A scan button in the search field reads QR labels when scanLabel is set.
    init(
        _ title: Text, text: Binding<String>, prompt: Text, filter: ListFilter? = nil, pinned: AnyView? = nil,
        isBusy: Bool = false, scanLabel: (() -> Void)? = nil,
        corner: AnyView? = nil, selection: Selection? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        search = ListSearch(text: text, prompt: prompt, isBusy: isBusy, scanLabel: scanLabel)
        self.filter = filter
        self.pinned = pinned
        self.corner = corner
        self.selection = selection
        self.content = content()
    }

    var body: some View {
        page
            .navigationTitle(title)
            .onChange(of: active == nil) { if active != nil { isSearching = false } }
            // Publish one command for the visible list. Replacing the closure during layout
            // can keep the scene updating focus as a filtered list opens above another list.
            .onAppear { find = KeyboardAction { [focus = $isSearching] in focus.wrappedValue = true } }
            .onDisappear { find = nil }
            .focusedSceneValue(\.searchList, active == nil ? find : nil)
    }

    private var field: SearchField { SearchField(search: search, focus: $isSearching) }

    @ViewBuilder private var page: some View {
        if depth > 0 {
            content
                .modifier(BelowBar())
                .contentMargins(.top, 0, for: .scrollContent)
                .safeAreaBar(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        if let active {
                            SelectionHead(selection: active)
                        } else {
                            field
                                .padding(.horizontal, BarSize.margin)
                                .padding(.bottom, pinned == nil ? 8 : 2)
                            pinned
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let filter {
                        ToolbarItem(placement: .topBarTrailing) { FilterButton(filter: filter) }
                    }
                }
        } else {
            root
                .toolbarVisibility(.hidden, for: .navigationBar)
        }
    }

    /// The selection that somebody makes right now.
    private var active: Selection? { selection.flatMap { $0.isActive ? $0 : nil } }

    @ViewBuilder private var root: some View {
        if layout.isWide {
            WideListRoot(
                title: title, field: field, filter: filter, pinned: pinned, selection: active, content: scrolled
            )
        } else if layout.isLow {
            scrolled
                .modifier(BelowBar())
                .contentMargins(.top, 0, for: .scrollContent)
                .safeAreaBar(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        // An iPhone on its side has no safe area above the row.
                        Group {
                            if let active {
                                SelectionHead(selection: active)
                            } else {
                                TopButtons(filter: filter) { field.floated }
                            }
                        }
                        .padding(.top, BarSize.row - BarSize.button)
                        pinned
                    }
                }
        } else {
            NarrowListRoot(
                title: title, search: search, isSearching: $isSearching, filter: filter, pinned: pinned,
                selection: active, content: scrolled
            )
        }
    }

    @ViewBuilder private var scrolled: some View {
        if let corner {
            content.modifier(ButtonBelow(button: corner))
        } else if layout.hasScanButton {
            // Keep the list and its scroll position when the bar for the selection appears.
            content.modifier(ButtonBelow(button: active == nil ? AnyView(ScanButton()) : AnyView(EmptyView())))
        } else {
            content
        }
    }
}

/// What VoiceOver finds of a list that scrolls under a bar. A finger on the bar has to find the field and the buttons,
/// not the rows under them, and the order of the page has to begin with the bar. Of two elements at one place,
/// VoiceOver takes the last one in the order, so the list has to end where the bar begins. This has to be around
/// everything that belongs to the list.
struct BelowBar: ViewModifier {
    /// How far the rows are in sight above the safe area.
    var room: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .contain)
            .contentShape(.accessibility, Area(room: room))
            .accessibilitySortPriority(-1)
    }

    /// At the other edges the list goes on to the edge of the screen, and so does the scan button.
    private nonisolated struct Area: Shape {
        let room: CGFloat

        func path(in rect: CGRect) -> Path {
            Path(
                CGRect(
                    x: rect.minX - 100, y: rect.minY - room, width: rect.width + 200, height: rect.height + room + 200
                )
            )
        }
    }
}

/// The row with the filter button and the account button, and what is left of them.
struct TopButtons<Leading: View>: View {
    let filter: ListFilter?
    @ViewBuilder let leading: Leading

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: BarSize.spacing) {
                leading
                if let filter {
                    FilterButton(filter: filter)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
                AccountButton()
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .padding(.horizontal, BarSize.margin)
            .frame(height: BarSize.row, alignment: .top)
        }
    }
}

struct FilterButton: View {
    let filter: ListFilter

    var body: some View {
        Button(action: filter.action) {
            Label {
                Text(.Shell.filters)
            } icon: {
                Image(systemName: "line.3.horizontal.decrease")
                    .symbolVariant(filter.count > 0 ? .circle.fill : .none)
            }
            .labelStyle(.iconOnly)
            .barSymbol()
        }
        .accessibilityValue(filter.count > 0 ? Text(filter.count, format: .number) : Text(verbatim: ""))
        .hoverEffect(.highlight)
        .accessibilityIdentifier("filters")
    }
}

/// What the search field of a list shows.
struct ListSearch {
    @Binding var text: String
    let prompt: Text
    var isBusy = false
    var scanLabel: (() -> Void)?
}

/// The text of the query. Its size is limited, as in the bars of the system, because it is one row.
struct SearchField: View {
    let search: ListSearch
    let focus: FocusState<Bool>.Binding
    /// 0 for a field that lies on the page, 1 for one that floats over a list.
    var floating: CGFloat = 0

    /// The field in one row with the buttons, made of the same glass.
    var floated: SearchField { SearchField(search: search, focus: focus, floating: 1) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.brandMuted)
                .opacity(search.isBusy ? 0 : 1)
                .overlay { if search.isBusy { ProgressView().controlSize(.small) } }
                // A quick answer needs no sign that something is under way.
                .animation(search.isBusy ? .default.delay(0.4) : .default, value: search.isBusy)
                .accessibilityHidden(true)
            field
            if !search.text.isEmpty {
                Button {
                    search.text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.brandMuted)
                        .frame(width: BarSize.button, height: BarSize.button)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel(Text(.Shell.clearSearch))
                .accessibilityIdentifier("clear-search")
            } else if let scanLabel = search.scanLabel {
                Button(action: scanLabel) {
                    Image(systemName: "qrcode.viewfinder")
                        .foregroundStyle(.tint)
                        .frame(width: BarSize.button, height: BarSize.button)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel(Text(.Camera.scanLabel))
                .accessibilityShowsLargeContentViewer { Label(.Camera.scanLabel, systemImage: "qrcode.viewfinder") }
                .accessibilityIdentifier("scan-label")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 14)
        .frame(height: BarSize.button)
        .background(Color(.tertiarySystemFill).opacity(1 - floating), in: .capsule)
        .glassEffect(floating > 0.5 ? .regular.interactive() : .identity, in: .capsule)
    }

    private var field: some View {
        TextField(text: search.$text, prompt: search.prompt.foregroundStyle(.brandMuted)) { search.prompt }
            .focused(focus)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .accessibilityAddTraits(.isSearchField)
            .accessibilityIdentifier("search")
    }
}
