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
    var isLow = false
    var isLargeText = false
    /// Whether an item stands next to the list.
    var isNarrowed = false
    /// Whether the person can add items.
    var hasScanButton = false

    var isWide: Bool { size.width >= Self.wide && !isLow }
    /// Whether an item opens next to its list. In large text two columns leave no room for words.
    var hasTwoColumns: Bool { isWide && (!isLargeText || size.width >= Self.roomy) }
    var listWidth: CGFloat { size.width >= Self.roomy ? 356 : 308 }

    /// Whether the tabs are in the top row, and not in a sidebar.
    var hasTabsOnTop: Bool { isWide && top > windowTop }
    /// Whether the title and the search field fit into the top row.
    var hasRoomOnTop: Bool { !hasTabsOnTop || size.width >= Self.roomy }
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
