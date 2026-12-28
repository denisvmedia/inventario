import InventarioCore
import Observation
import SwiftUI

/// A page that looks the same again after the app has left the memory, for example with its filters.
protocol KeptPage: AnyObject {
    /// What the page has to know for that. Nil when it has nothing to say.
    var kept: String? { get }
}

/// One set of choices per open page. Switching between one and two columns rebuilds the
/// destination view, but the same page is still on the navigation path.
@Observable
final class PageState<Value> {
    var value: Value

    init(_ value: Value) { self.value = value }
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

    /// The page that opens another one or goes away. Its work can end after the person has left it, and then it must
    /// not touch the page that is in its place now.
    enum Page: Hashable {
        case root(AppTab)
        case step(AppTab, Step)
        case modal(Modal.ID)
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
        /// What the pages of each tab have kept, by their depth in the path.
        var kept: [AppTab: [Int: String]] = [:]
    }

    private struct Keeper {
        weak var page: (any KeptPage)?
    }

    private(set) var tab: AppTab
    private(set) var paths: [AppTab: [Route]]
    private(set) var modal: Modal?
    /// How often the person has tapped each tab while its root was in sight.
    private(set) var returns: [AppTab: Int] = [:]
    /// Waits until the present sheet or cover is gone. The system shows only one at a time.
    @ObservationIgnored private var next: Route?
    @ObservationIgnored private var keepers: [Page: Keeper] = [:]
    /// In memory only. Closing the page drops its choices, even if the same route opens again.
    @ObservationIgnored private var pageStates: [Page: AnyObject] = [:]
    /// What pages have kept that nobody has opened since the start of the app.
    @ObservationIgnored private var restored: [AppTab: [Int: String]] = [:]

    /// The paths belong to one inventory. In another one, only the tab stays. `form` is one that is still open there. A
    /// cover does not come back: a camera that opens by itself is a surprise, and the pictures of a viewer are on the
    /// page below it. The page of the lock asks for the PIN, and the lock screen has just done that.
    init(_ place: Place?, in inventory: Inventory.ID, form: Route? = nil) {
        tab = place?.tab ?? .items
        modal = form.map(Modal.init)
        let isHere = place?.inventory == inventory
        paths = (isHere ? place?.paths ?? [:] : [:]).mapValues { $0.last == .appLock ? $0.dropLast() : $0 }
        restored = isHere ? place?.kept ?? [:] : [:]
        // The app can end before it keeps the place. Then the page that the form goes back to is missing.
        if case .editItem(let id) = form, !path(of: tab).contains(.item(id: id)) { paths[tab] = [.item(id: id)] }
    }

    func place(in inventory: Inventory.ID) -> Place {
        var kept = restored
        for (page, keeper) in keepers {
            if let (tab, depth) = Self.position(of: page) { kept[tab, default: [:]][depth] = keeper.page?.kept }
        }
        return Place(inventory: inventory, tab: tab, paths: paths, kept: kept)
    }

    // MARK: - What a page keeps

    func state<Value>(of page: Page, initial: Value) -> PageState<Value> {
        if let existing = pageStates[page] as? PageState<Value> { return existing }
        let state = PageState(initial)
        if case .step = page, isThere(page) { pageStates[page] = state }
        return state
    }

    /// `keeper` is asked for what `page` keeps when the app leaves the screen.
    func keep(_ keeper: any KeptPage, of page: Page) {
        keepers[page] = Keeper(page: keeper)
    }

    /// What `page` has kept. It is good for one time.
    func takeKept(of page: Page) -> String? {
        Self.position(of: page).flatMap { restored[$0.tab]?.removeValue(forKey: $0.depth) }
    }

    /// 0 is the depth of the root. A sheet and a cover keep nothing.
    private static func position(of page: Page) -> (tab: AppTab, depth: Int)? {
        switch page {
        case .root(let tab): (tab, 0)
        case .step(let tab, let step): (tab, step.depth)
        case .modal: nil
        }
    }

    private func setPath(_ path: [Route], of tab: AppTab) {
        let same = zip(self.path(of: tab), path).prefix { $0 == $1 }.count
        restored[tab] = restored[tab]?.filter { $0.key <= same }
        paths[tab] = path
        keepers = keepers.filter { isThere($0.key) }
        pageStates = pageStates.filter { page, _ in
            guard case .step(let owner, let step) = page else { return false }
            return owner != tab || step.depth <= same
        }
    }

    // MARK: - Going somewhere

    /// Opens a page after `page` and in the place of everything that was after it. So a second tap on a row does not
    /// open the page twice, and a row of a list replaces the item next to it. A sheet or a cover goes away when a page
    /// opens from it. Nothing opens from a page that is gone or that has a sheet or a cover over it.
    func open(_ route: Route, after page: Page) {
        guard isInSight(page) else { return }
        guard route.presentation == .page else { return present(route) }
        if route.isReview, tab(of: page) != .inbox {
            // What the server finds on files waits in the Inbox, wherever they come from.
            setPath([route], of: .inbox)
            tab = .inbox
            modal = nil
            return
        }
        switch page {
        case .root(let tab): setPath([route], of: tab)
        case .step(let tab, let step): setPath(path(of: tab).prefix(step.depth) + [route], of: tab)
        // The viewer names what a file belongs to, and that can be the page below it.
        case .modal: if path(of: tab).last != route { setPath(path(of: tab) + [route], of: tab) }
        }
        modal = nil
    }

    /// Leaves `page` and what was opened from it, unless it is gone already. A root stays.
    func close(_ page: Page) {
        guard isThere(page) else { return }
        switch page {
        case .root: break
        case .step(let tab, let step): setPath(Array(path(of: tab).prefix(step.depth - 1)), of: tab)
        case .modal: modal = nil
        }
    }

    /// Leaves `page` and shows the root of a tab.
    func close(_ page: Page, for tab: AppTab) {
        guard isThere(page) else { return }
        close(page)
        setPath([], of: tab)
        self.tab = tab
    }

    private func tab(of page: Page) -> AppTab {
        switch page {
        case .root(let tab), .step(let tab, _): tab
        case .modal: tab
        }
    }

    fileprivate func isThere(_ page: Page) -> Bool {
        switch page {
        case .root: true
        case .step(let tab, let step): steps(of: tab).contains(step)
        case .modal(let id): modal?.id == id
        }
    }

    private func isInSight(_ page: Page) -> Bool {
        if case .modal = page { isThere(page) } else { isThere(page) && modal == nil && next == nil }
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
    fileprivate var way: (navigator: Navigator, page: Navigator.Page)?

    func callAsFunction(_ route: Route) {
        withAnimation { if let way { way.navigator.open(route, after: way.page) } }
    }

    /// Gets the same model if a window resize moved this page into another navigation stack.
    func state<Value>(initial: Value) -> PageState<Value> {
        guard let way else { return PageState(initial) }
        return way.navigator.state(of: way.page, initial: initial)
    }

    /// What the page that calls it has kept before the app left the memory.
    var kept: String? { way.flatMap { $0.navigator.takeKept(of: $0.page) } }

    func keep(_ keeper: any KeptPage) { way.map { $0.navigator.keep(keeper, of: $0.page) } }
}

/// Leaves the page, the sheet or the cover that calls it. It also works for an item next to its list, where `dismiss`
/// does nothing.
struct CloseAction {
    fileprivate var way: (navigator: Navigator, page: Navigator.Page)?

    func callAsFunction() {
        withAnimation { if let way { way.navigator.close(way.page) } }
    }

    /// A successful move out of this inventory or to Trash also closes an item next to its list.
    func items(_ ids: Set<String>) {
        guard let navigator = way?.navigator, !ids.isEmpty else { return }
        for (tab, path) in navigator.paths {
            if let index = path.firstIndex(where: { route in
                if case .item(let id) = route { return ids.contains(id) }
                return false
            }) {
                navigator.close(.step(tab, .init(depth: index + 1, route: path[index])))
            }
        }
    }

    /// Leaves at once, when the page has made its own way out.
    func withoutAnimation() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { if let way { way.navigator.close(way.page) } }
    }

    /// Leaves the page, the sheet or the cover for the root of a tab.
    func callAsFunction(for tab: AppTab) {
        withAnimation { if let way { way.navigator.close(way.page, for: tab) } }
    }

    /// Whether the person has left the page. A page can also go away with its inventory, and it comes back with it.
    var isDone: Bool { way.map { !$0.navigator.isThere($0.page) } ?? false }
}

extension EnvironmentValues {
    @Entry var open = OpenAction()
    @Entry var close = CloseAction()
    /// The item next to the list, so that the list can mark its row.
    @Entry var openItem: String?
}

extension View {
    /// Gives a page the actions that open the next one and close it.
    func actions(of page: Navigator.Page, in navigator: Navigator) -> some View {
        environment(\.open, OpenAction(way: (navigator, page)))
            .environment(\.close, CloseAction(way: (navigator, page)))
    }
}
