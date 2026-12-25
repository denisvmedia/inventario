import InventarioCore
import Observation
import SwiftUI

/// A page that looks the same again after the app has left the memory, for example with its filters.
protocol KeptPage: AnyObject {
    /// What the page has to know for that. Nil when it has nothing to say.
    var kept: String? { get }
}

/// Where the person is in an inventory: the tab, the path of each tab, and the sheet or cover on top.
@Observable
final class Navigator {
    /// A page of a path. Its position is a part of it, because one route can be in a path twice.
    struct Step: Hashable {
        /// 1 for the first page after the root of the tab.
        let depth: Int
        let route: Route
    }

    /// Where a page is.
    struct Position: Hashable {
        let tab: AppTab
        /// 0 for the root of the tab.
        let depth: Int
    }

    /// A sheet or a cover. Each opening is a new one, also of the same route.
    struct Modal: Identifiable {
        let id = UUID()
        let route: Route
    }

    /// What comes back after the app has left the memory.
    nonisolated struct Place: Codable, Equatable, Sendable {
        var inventory: Inventory.ID
        var tab: AppTab
        var paths: [AppTab: [Route]]
        /// An open form. A cover does not come back: a camera that opens by itself is a surprise, and the pictures of a
        /// viewer are on the page below it.
        var sheet: Route?
        /// What the pages of each tab have kept, by their position in the path.
        var kept: [AppTab: [Int: String]] = [:]
    }

    private struct Page {
        weak var page: (any KeptPage)?
    }

    private(set) var tab: AppTab
    private(set) var paths: [AppTab: [Route]]
    private(set) var modal: Modal?
    /// How often the person has tapped each tab while its root was in sight.
    private(set) var returns: [AppTab: Int] = [:]
    /// Waits until the present sheet or cover is gone. The system shows only one at a time.
    @ObservationIgnored private var next: Route?
    @ObservationIgnored private var pages: [Position: Page] = [:]
    /// What pages have kept that nobody has opened since the start of the app.
    @ObservationIgnored private var restored: [AppTab: [Int: String]] = [:]

    /// The paths belong to one inventory. In another one, only the tab stays.
    init(_ place: Place?, in inventory: Inventory.ID) {
        tab = place?.tab ?? .items
        guard let place, place.inventory == inventory else {
            paths = [:]
            return
        }
        paths = place.paths
        modal = place.sheet.map(Modal.init)
        restored = place.kept
    }

    func place(in inventory: Inventory.ID) -> Place {
        let sheet = modal.map(\.route).flatMap { $0.presentation == .sheet ? $0 : nil }
        var kept = restored
        for (position, page) in pages { kept[position.tab, default: [:]][position.depth] = page.page?.kept }
        return Place(inventory: inventory, tab: tab, paths: paths, sheet: sheet, kept: kept)
    }

    // MARK: - What a page keeps

    /// The page at `position` is asked for what it keeps when the app leaves the screen.
    func keep(_ page: any KeptPage, at position: Position) {
        pages[position] = Page(page: page)
    }

    /// What the page at `position` has kept. It is good for one time.
    func takeKept(at position: Position) -> String? {
        restored[position.tab]?.removeValue(forKey: position.depth)
    }

    private func setPath(_ path: [Route], of tab: AppTab) {
        let same = zip(self.path(of: tab), path).prefix { $0 == $1 }.count
        restored[tab] = restored[tab]?.filter { $0.key <= same }
        pages = pages.filter { $0.key.tab != tab || $0.key.depth <= same }
        paths[tab] = path
    }

    // MARK: - Going somewhere

    /// Opens a page after the one at `position` and in the place of everything that was after it. So a second tap on a
    /// row does not open the page twice, and a row of a list replaces the item next to it. `position` is nil for a
    /// sheet or a cover, which goes away when a page opens.
    func open(_ route: Route, after position: Position?) {
        guard route.presentation == .page else { return present(route) }
        modal = nil
        next = nil
        let tab = position?.tab ?? tab
        let path = path(of: tab)
        setPath(path.prefix(position?.depth ?? path.count) + [route], of: tab)
    }

    /// Leaves the page at `position`, or the sheet or the cover when it is nil.
    func close(_ position: Position?) {
        if let position {
            setPath(Array(path(of: position.tab).prefix(max(position.depth - 1, 0))), of: position.tab)
        } else {
            modal = nil
        }
    }

    /// A tap on the tab that is open leads to its root, and the next one is for the root itself.
    func choose(_ tab: AppTab) {
        if tab != self.tab {
            self.tab = tab
        } else if path(of: tab).isEmpty {
            returns[tab, default: 0] += 1
        } else {
            setPath([], of: tab)
        }
    }

    private func present(_ route: Route) {
        if modal == nil {
            modal = Modal(route: route)
        } else {
            next = route
            modal = nil
        }
    }

    /// The sheet or the cover is gone from the screen.
    func modalClosed() {
        modal = next.map(Modal.init) ?? modal
        next = nil
    }

    // MARK: - The paths

    func path(of tab: AppTab) -> [Route] { paths[tab] ?? [] }

    /// The position of the item that stands next to its list on a wide window: the first one that was opened from an
    /// item list. Nil when there is none.
    func itemBesideList(of tab: AppTab) -> Int? {
        let path = path(of: tab)
        return path.indices.first { index in
            path[index].isItem && (index == 0 ? tab == .items : path[index - 1].isItemList)
        }
    }

    /// The pages of a path from `start` to `end`, as the steps of a navigation stack.
    func steps(of tab: AppTab, from start: Int = 0, to end: Int? = nil) -> [Step] {
        let path = path(of: tab)
        let range = min(start, path.count)..<min(end ?? path.count, path.count)
        return range.map { Step(depth: $0 + 1, route: path[$0]) }
    }

    /// Takes over what a navigation stack has done to its part of the path, such as a swipe back. A stack that goes
    /// back also takes away what was after its part.
    func setSteps(_ steps: [Step], of tab: AppTab, from start: Int = 0, to end: Int? = nil) {
        let path = path(of: tab)
        guard start <= path.count else { return }
        let part = start..<min(end ?? path.count, path.count)
        let routes = steps.map(\.route)
        setPath(path[..<start] + routes + (routes.count >= part.count ? path[part.upperBound...] : []), of: tab)
    }
}

/// Opens a page, a sheet or a cover from the page that calls it.
struct OpenAction {
    var navigator: Navigator?
    /// Nil in a sheet and in a cover.
    var position: Navigator.Position?

    func callAsFunction(_ route: Route) {
        withAnimation { navigator?.open(route, after: position) }
    }

    /// What the page that calls it has kept before the app left the memory.
    var kept: String? { position.flatMap { navigator?.takeKept(at: $0) } }

    func keep(_ page: any KeptPage) {
        if let position { navigator?.keep(page, at: position) }
    }
}

/// Leaves the page, the sheet or the cover that calls it. It also works for an item next to its list, where `dismiss`
/// does nothing.
struct CloseAction {
    var navigator: Navigator?
    var position: Navigator.Position?

    func callAsFunction() {
        withAnimation { navigator?.close(position) }
    }
}

extension EnvironmentValues {
    @Entry var open = OpenAction()
    @Entry var close = CloseAction()
    /// The item next to the list, so that the list can mark its row.
    @Entry var openItem: String?
}

extension View {
    /// Tells the actions of a page where it is.
    func position(_ position: Navigator.Position?, in navigator: Navigator) -> some View {
        environment(\.open, OpenAction(navigator: navigator, position: position))
            .environment(\.close, CloseAction(navigator: navigator, position: position))
    }
}
