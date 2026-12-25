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
/// the scan button are parts of this view.
struct ListPage<Content: View>: View {
    @Environment(\.frameLayout) private var layout
    @Environment(\.depth) private var depth
    private let title: Text
    @Binding private var text: String
    private let prompt: Text
    private let filter: ListFilter?
    private let content: Content

    init(
        _ title: Text, text: Binding<String>, prompt: Text, filter: ListFilter? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.filter = filter
        self.content = content()
    }

    var body: some View {
        page.navigationTitle(title)
    }

    @ViewBuilder private var page: some View {
        if depth > 0 {
            content
                .safeAreaBar(edge: .top, spacing: 0) {
                    SearchField(text: $text, prompt: prompt)
                        .padding(.horizontal, BarSize.margin)
                        .padding(.bottom, 8)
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

    @ViewBuilder private var root: some View {
        if layout.isWide {
            WideListRoot(title: title, text: $text, prompt: prompt, filter: filter, content: scrolled)
        } else if layout.isLow {
            scrolled.safeAreaBar(edge: .top, spacing: 0) {
                // An iPhone on its side has no safe area above the row.
                TopButtons(filter: filter) { SearchField(text: $text, prompt: prompt) }
                    .padding(.top, BarSize.row - BarSize.button)
            }
        } else {
            NarrowListRoot(title: title, text: $text, prompt: prompt, filter: filter, content: scrolled)
        }
    }

    @ViewBuilder private var scrolled: some View {
        if layout.hasScanButton { content.modifier(ScanButtonBelow()) } else { content }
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
        .accessibilityIdentifier("filters")
    }
}

/// The text of the query. Its size is limited, as in the bars of the system, because it is one row.
struct SearchField: View {
    @Binding var text: String
    let prompt: Text
    var focus: FocusState<Bool>.Binding?
    /// 0 for a field that lies on the page, 1 for one that floats over a list.
    var floating: CGFloat = 0

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.brandMuted).accessibilityHidden(true)
            field
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.brandMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.Shell.clear))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, 14)
        .frame(height: BarSize.button)
        .background(Color(.tertiarySystemFill).opacity(1 - floating), in: .capsule)
        .glassEffect(floating > 0.5 ? .regular.interactive() : .identity, in: .capsule)
    }

    @ViewBuilder private var field: some View {
        let field = TextField(text: $text, prompt: prompt.foregroundStyle(.brandMuted)) { prompt }
            .submitLabel(.search)
            .autocorrectionDisabled()
            .accessibilityIdentifier("search")
        if let focus { field.focused(focus) } else { field }
    }
}
