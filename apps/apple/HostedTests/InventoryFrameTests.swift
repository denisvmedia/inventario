import SwiftUI
import Testing
import UIKit

@testable import InventarioApp
@testable import InventarioCore

/// Runs inside the app, because only a window opens sheets and gives a navigation stack a reason to change its path.
@MainActor
struct InventoryFrameTests {
    /// A server that is out of reach.
    private struct NoServer: InventoryService {
        func inventories() async throws -> [Inventory] { throw Failure.network }
        func defaultInventory() async throws -> Inventory.ID? { throw Failure.network }
        func create(_ inventory: NewInventory) async throws -> Inventory { throw Failure.network }
        func invitation(_ token: String) async throws -> Invitation { throw Failure.network }
        func accept(invitation token: String) async throws -> Inventory.ID { throw Failure.network }
        func locations(of inventory: Inventory) async throws -> [Location] { throw Failure.network }
        func areas(of inventory: Inventory) async throws -> [Area] { throw Failure.network }
        func itemTypes(of inventory: Inventory) async throws -> [ItemType] { throw Failure.network }
        func tags(of inventory: Inventory) async throws -> [ItemTag] { throw Failure.network }
        func sellers(of inventory: Inventory) async throws -> [Seller] { throw Failure.network }
        func customFields(of inventory: Inventory) async throws -> [CustomField] { throw Failure.network }
        func savedViews(of inventory: Inventory) async throws -> [SavedView] { throw Failure.network }
        func inboxCount(of inventory: Inventory) async throws -> Int { throw Failure.network }
    }

    /// Shows one inventory after the other, as `HomeView` does.
    @MainActor
    @Observable
    final class Desk {
        var workspace: Workspace
        var navigator: Navigator
        let sidebar = SidebarKeeper.Choice()
        let sheets = ItemSheets()

        init(_ workspace: Workspace) {
            self.workspace = workspace
            navigator = Navigator(nil, in: workspace.inventory.id)
        }
    }

    private struct DeskView: View {
        let desk: Desk

        var body: some View {
            InventoryFrame(
                workspace: desk.workspace, navigator: desk.navigator, uploads: Uploads(), sidebar: desk.sidebar,
                sheets: desk.sheets
            )
            .id(desk.workspace.inventory.id)
        }
    }

    private let active: Connections.Active
    private let desk: Desk
    private let window: UIWindow
    private var navigator: Navigator { desk.navigator }

    init() async throws {
        let account = Account(id: "one", name: "Made-up Person", email: "person@example.org")
        let session = Session(
            account: account, access: Secret("access"), refresh: nil, csrf: nil, expiresAt: .distantFuture
        )
        let store = MemorySessionStore(
            SavedConnection(endpoint: try Endpoint("home.example"), scope: "scope", session: session)
        )
        let connections = Connections(plane: .inventory, client: AppClient(device: .iPhone), store: store)
        try await connections.restore()
        active = try #require(await connections.active)
        desk = Desk(try Self.workspace("home", of: active))
        let folder = URL.temporaryDirectory.appending(path: "hosted-tests")
        let home = Home(
            active, account: account, service: NoServer(),
            folders: AccountFolders(lasting: folder.appending(path: "lasting"), cache: folder.appending(path: "cache"))
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: DeskView(desk: desk).environment(home))
        window.isHidden = false
    }

    private static func workspace(_ name: String, of active: Connections.Active) throws -> Workspace {
        let inventory = Inventory(
            id: name, slug: name, name: name, icon: "", description: "", currency: "EUR", role: .owner,
            hiddenSections: [], isMigrating: false
        )
        return Workspace(
            inventory, among: [inventory], active: active, owner: try #require(active.owner), service: NoServer()
        )
    }

    /// Waits until the window shows what the navigator says, and a little longer, in case something changes it again.
    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(500))
    }

    private var presented: UIViewController? { window.rootViewController?.presentedViewController }

    /// The controllers of a kind in the window that are on the screen, without those of a sheet.
    private func controllers<Kind: UIViewController>(_ kind: Kind.Type) -> [Kind] {
        func all(in controller: UIViewController) -> [UIViewController] {
            [controller] + controller.children.flatMap(all)
        }
        return window.rootViewController.map(all)?.compactMap { $0 as? Kind }
            .filter { $0.viewIfLoaded?.window != nil } ?? []
    }

    /// The window goes from wide to narrow and back. In a wide one the item is in a navigation stack of its own.
    @Test
    func anotherWidthKeepsThePathAndTheSheet() async throws {
        defer { window.isHidden = true }
        window.frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let path: [Route] = [.items(query: "tag=a"), .item(id: "1"), .history(item: "1")]
        path.forEach(open)
        let form = Route.editItem(id: "1")
        open(form)
        try await wait { presented != nil }
        let sheet = try #require(presented)

        for (width, stacks) in [(400, 1), (1000, 2), (400, 1)] as [(CGFloat, Int)] {
            window.frame.size.width = width
            try await wait { controllers(UINavigationController.self).count == stacks }
            #expect(controllers(UINavigationController.self).count == stacks)
            #expect(navigator.path(of: .items) == path)
            #expect(navigator.modal?.route == form)
            // Another sheet with the same form would lack what the person has typed.
            #expect(presented === sheet)
        }
    }

    /// The status editor used to be attached to the item page. Moving that page into the other
    /// navigation stack dismissed the sheet, including the sale price that had not been saved.
    @Test(arguments: [true, false])
    func statusSheetStaysWithTheItemWhenTheWindowResizes(startWide: Bool) async throws {
        defer { window.isHidden = true }
        window.frame = CGRect(x: 0, y: 0, width: startWide ? 768 : 375, height: 900)
        let item = try Item.sample()
        let route = Route.item(id: item.id)
        open(route)
        let initialCount = startWide ? 2 : 1
        try await wait { controllers(UINavigationController.self).count == initialCount }
        try #require(controllers(UINavigationController.self).count == initialCount)

        let acts = ItemActs(item.id, in: desk.workspace, banners: nil)
        desk.sheets.form = .status(item, acts)
        try await wait { presented != nil }
        let sheet = try #require(presented)
        for wide in [!startWide, startWide] {
            window.frame.size.width = wide ? 768 : 375
            let count = wide ? 2 : 1
            try await wait { controllers(UINavigationController.self).count == count }
            #expect(controllers(UINavigationController.self).count == count)
            #expect(navigator.path(of: .items) == [route])
            #expect(presented === sheet)
            #expect(!sheet.isBeingDismissed)
        }
        desk.sheets.form = nil
        try await wait { presented == nil }
        #expect(presented == nil)
    }

    /// Moving the item to another stack used to dismiss the camera and send its shots before confirmation.
    @Test
    func theItemCameraStaysOpenAcrossAColumnChange() async throws {
        defer { window.isHidden = true }
        window.frame = CGRect(x: 0, y: 0, width: 768, height: 900)
        let route = Route.item(id: "1")
        open(route)
        try await wait { controllers(UINavigationController.self).count == 2 }
        try #require(controllers(UINavigationController.self).count == 2)
        let step = try #require(navigator.steps(of: .items).last)
        let page = Navigator.Page.step(.items, step)
        let attaching = navigator.state(of: page, initial: Attaching()).value
        attaching.cover = .photos
        try await wait { presented != nil }
        let camera = try #require(presented)

        window.frame.size.width = 375
        try await wait { window.frame.width == 375 }
        #expect(navigator.path(of: .items) == [route])
        #expect(presented === camera)
        #expect(!camera.isBeingDismissed)
        #expect(attaching.cover == .photos)

        attaching.cover = nil
        try await wait { presented == nil && controllers(UINavigationController.self).count == 1 }
        #expect(presented == nil)
        #expect(controllers(UINavigationController.self).count == 1)
        open(.item(id: "2"))
        let next = try #require(navigator.steps(of: .items).last)
        #expect(navigator.state(of: .step(.items, next), initial: Attaching()).value !== attaching)
    }

    @Test
    func theFormOpensWhenTheCameraIsGone() async throws {
        defer { window.isHidden = true }
        open(.scan(area: nil))
        try await wait { presented != nil }
        let camera = try #require(presented)

        let form = Route.newItem(NewItem(area: "a1"))
        navigator.open(form, after: .modal(try #require(navigator.modal).id))
        try await wait { presented != nil && presented != camera }

        #expect(navigator.modal?.route == form)
        #expect(try #require(presented) != camera)
        #expect(presented?.isBeingDismissed == false)
    }

    /// The tabs of each inventory are new, and the system would show its own choice.
    @Test
    func theSidebarStaysInAnotherInventory() async throws {
        defer { window.isHidden = true }
        // Only an iPad has a sidebar.
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        try await wait { sidebar != nil }
        #expect(sidebar?.isHidden == true)

        for isHidden in [false, true] {
            sidebar?.isHidden = isHidden
            let old = sidebar
            try await wait { true }
            let next = desk.workspace.inventory.id + "+"
            desk.workspace = try Self.workspace(next, of: active)
            desk.navigator = Navigator(nil, in: next)
            try await wait { sidebar != nil && sidebar !== old }

            #expect(sidebar !== old)
            #expect(sidebar?.isHidden == isHidden)
        }
    }

    /// iOS 26.0 crashes when the tabs are gone before the animation of their sidebar has ended. It also does when they
    /// are gone before the animation has begun, but nobody taps two places in the same moment.
    @Test
    func anotherInventoryOpensWhileTheSidebarMoves() async throws {
        defer { window.isHidden = true }
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        try await wait { sidebar != nil }

        for pause in [100, 200, 300] {
            let old = try #require(sidebar)
            old.isHidden.toggle()
            try await Task.sleep(for: .milliseconds(pause))
            let next = desk.workspace.inventory.id + "+"
            desk.workspace = try Self.workspace(next, of: active)
            desk.navigator = Navigator(nil, in: next)
            try await wait { sidebar != nil && sidebar !== old }
            #expect(try #require(sidebar) !== old)
        }
        try await Task.sleep(for: .seconds(1))
    }

    private var sidebar: UITabBarController.Sidebar? { controllers(UITabBarController.self).first?.sidebar }

    /// Opens a route from the last page of the items.
    private func open(_ route: Route) {
        let last = navigator.steps(of: .items).last
        navigator.open(route, after: last.map { .step(.items, $0) } ?? .root(.items))
    }
}
