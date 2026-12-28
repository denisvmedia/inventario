import SwiftUI

/// How the window lays out the pages of a tab. It follows the size of the window at run time, not the device.
struct FrameLayout: Equatable {
    /// From this width on, an item list has room for more than one column, and an item opens next to it. A window that
    /// is wide but low, such as an iPhone on its side, keeps the form of an iPhone.
    static let wide: CGFloat = 700
    /// From this width on, the tabs in the top row leave room for the title and the search field.
    private static let roomy: CGFloat = 1000

    /// The size of the tab without a sidebar.
    var size = CGSize.zero
    /// How far the safe area of the window and the one of the tab are from the top. The tabs are between the two when
    /// they are in the top row.
    var windowTop: CGFloat = 0
    var top: CGFloat = 0
    /// How wide the row with the tabs is. It is in the middle of the window.
    var tabsWidth: CGFloat = 0
    var isLow = false
    var isLargeText = false
    /// Whether an item stands next to the list.
    var isNarrowed = false
    /// Whether the person can add items.
    var hasScanButton = false

    var isWide: Bool { size.width >= Self.wide && !isLow }
    /// Whether an item opens next to its list. In large text two columns leave no room for words.
    /// During rotation the vertical size class can become regular before the landscape size changes.
    /// Keep a short window in one stack so a phone never moves its open pages twice in one rotation.
    var hasTwoColumns: Bool { isWide && size.height >= 480 && (!isLargeText || size.width >= Self.roomy) }
    var listWidth: CGFloat { size.width >= Self.roomy ? 356 : 308 }

    /// Whether the tabs are in the top row, and not in a sidebar.
    var hasTabsOnTop: Bool { isWide && top > windowTop }
    /// Whether the title and the search field fit into the top row.
    var hasRoomOnTop: Bool {
        !hasTabsOnTop || size.width >= Self.roomy && fieldWidth >= (isLargeText ? Self.usualField : 160)
    }

    /// The width of the search field in the top row, between the tabs and two buttons.
    var fieldWidth: CGFloat {
        guard hasTabsOnTop else { return Self.usualField }
        let buttons = 2 * (BarSize.button + BarSize.spacing) + BarSize.margin
        return min((size.width - tabsWidth) / 2 - buttons - 12, Self.usualField)
    }

    private static let usualField: CGFloat = 228
}

extension EnvironmentValues {
    @Entry var frameLayout = FrameLayout()
    /// The position of the page in the path of its tab, 0 for the root.
    @Entry var depth = 0
}

/// The sizes of the row at the top of a list.
enum BarSize {
    static let row: CGFloat = 54
    static let button: CGFloat = 44
    static let spacing: CGFloat = 8
    static let margin: CGFloat = 16
}

/// The row and the space it reserves in the list must grow together with the text of the chips.
struct ChipRowHeight: ViewModifier {
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20

    func body(content: Content) -> some View {
        content.frame(height: max(48, line + 12))
    }
}

extension View {
    /// A symbol of a round button in the top row. It keeps its size, as in the bars of the system, and a long press
    /// shows it large to a person with large text.
    func barSymbol() -> some View {
        font(.system(size: 18, weight: .medium))
            .frame(width: 30, height: 30)
            .accessibilityShowsLargeContentViewer()
    }
}

/// Takes the filter button of an item list out of the list, which can be too narrow for it. The buttons stay at the
/// trailing edge of the window.
@Observable
final class TopRow {
    /// Whether there is a list with a top row.
    var isUsed = false
    var filter: ListFilter?
}

extension EnvironmentValues {
    @Entry var topRow: TopRow?
}
