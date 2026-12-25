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

    private let navigator = Navigator(nil, in: "home")
    private let root = Navigator.Position(tab: .items, depth: 0)
    private let window: UIWindow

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
        let active = try #require(await connections.active)
        let inventory = Inventory(
            id: "home", slug: "home", name: "Home", icon: "", description: "", currency: "EUR", role: .owner,
            hiddenSections: [], isMigrating: false
        )
        let workspace = Workspace(
            inventory, among: [inventory], active: active, owner: try #require(active.owner), service: NoServer()
        )
        let folder = URL.temporaryDirectory.appending(path: "hosted-tests")
        let home = Home(
            active, account: account, service: NoServer(),
            folders: AccountFolders(lasting: folder.appending(path: "lasting"), cache: folder.appending(path: "cache"))
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: InventoryFrame(workspace: workspace, navigator: navigator, uploads: Uploads()).environment(home)
        )
        window.isHidden = false
    }

    /// Waits until the window shows what the navigator says, and a little longer, in case something changes it again.
    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<100 where !isMet() { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(500))
    }

    private var presented: UIViewController? { window.rootViewController?.presentedViewController }

    /// The window goes from wide to narrow and back. In a wide one the item is in a navigation stack of its own.
    @Test
    func anotherWidthKeepsThePathAndTheSheet() async throws {
        defer { window.isHidden = true }
        window.frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let path: [Route] = [.items(query: "tag=a"), .item(id: "1"), .history(item: "1")]
        for (depth, route) in path.enumerated() {
            navigator.open(route, after: Navigator.Position(tab: .items, depth: depth))
        }
        let form = Route.editItem(id: "1")
        navigator.open(form, after: Navigator.Position(tab: .items, depth: path.count))
        try await wait { presented != nil }
        let sheet = try #require(presented)

        for width in [400, 1000, 400] as [CGFloat] {
            window.frame.size.width = width
            try await wait { true }
            #expect(navigator.path(of: .items) == path)
            #expect(navigator.modal?.route == form)
            // Another sheet with the same form would lack what the person has typed.
            #expect(presented === sheet)
        }
    }

    @Test
    func theFormOpensWhenTheCameraIsGone() async throws {
        defer { window.isHidden = true }
        navigator.open(.scan, after: root)
        try await wait { presented != nil }
        let camera = try #require(presented)

        let form = Route.newItem(NewItem(photos: ["1.jpeg"]))
        navigator.open(form, after: nil)
        try await wait { presented != nil && presented != camera }

        #expect(navigator.modal?.route == form)
        #expect(try #require(presented) != camera)
        #expect(presented?.isBeingDismissed == false)
    }
}
