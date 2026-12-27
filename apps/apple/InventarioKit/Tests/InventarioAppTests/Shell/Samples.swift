import Foundation
import Synchronization
import Testing

@testable import InventarioApp
@testable import InventarioCore

extension Inventory {
    /// Its name, slug and id are all `name`.
    static func sample(_ name: String, role: Role = .owner) -> Inventory {
        Inventory(
            id: name, slug: name, name: name, icon: "", description: "", currency: "EUR", role: role,
            hiddenSections: [], isMigrating: false
        )
    }
}

extension Connections.Active {
    /// A person who is signed in on a server that nobody asks.
    static func sample(account: String = "one", isBorrowed: Bool = false) async throws -> Connections.Active {
        let account = Account(id: account, name: "Made-up Person", email: "person@example.org")
        let session = Session(
            account: account, access: Secret("access"), refresh: nil, csrf: nil, expiresAt: .distantFuture
        )
        let store = MemorySessionStore(
            SavedConnection(endpoint: try Endpoint("home.example"), scope: "scope", session: session)
        )
        let connections = Connections(plane: .inventory, client: AppClient(device: .iPhone), store: store)
        try await connections.restore()
        guard var active = await connections.active else { throw Failure.unexpected }
        active.isBorrowed = isBorrowed
        return active
    }
}

/// The folders of an app on a device of its own. They go away with the test.
final class Device: Sendable {
    private let url = URL.temporaryDirectory.appending(path: "app-tests-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: url) }

    /// As a new start of the app opens them.
    var folders: AccountFolders {
        AccountFolders(lasting: url.appending(path: "lasting"), cache: url.appending(path: "cache"))
    }

    /// A start of the app with a person who is signed in.
    @MainActor
    func home(
        _ service: StubInventories, account: String = "one", isBorrowed: Bool = false
    ) async throws -> Home {
        let active = try await Connections.Active.sample(account: account, isBorrowed: isBorrowed)
        let account = try #require(active.account)
        return Home(active, account: account, service: service, folders: folders)
    }
}

/// Waits until `isMet`. The time limit of the test ends it, too.
@MainActor
func wait(until isMet: () -> Bool) async throws {
    while !isMet() { try await Task.sleep(for: .milliseconds(1)) }
}

/// Holds up what awaits `wait` until the test calls `end`.
nonisolated struct Hold {
    let wait: @Sendable () async -> Void
    let end: () -> Void

    init() {
        let (held, open) = AsyncStream.makeStream(of: Void.self)
        wait = { for await _ in held {} }
        end = { open.finish() }
    }
}

/// An inventory server without a network. Each list is empty until a test gives it an answer.
nonisolated final class StubInventories: InventoryService {
    struct Answers {
        var inventories: Result<[Inventory], Failure> = .success([])
        var preferred: Result<Inventory.ID?, Failure> = .success(nil)
        var invitation: Result<Invitation, Failure> = .failure(.missing)
        var locations: Result<[Location], Failure> = .success([])
        var areas: Result<[Area], Failure> = .success([])
        var itemTypes: Result<[ItemType], Failure> = .success([])
        var tags: Result<[ItemTag], Failure> = .success([])
        var customFields: Result<[CustomField], Failure> = .success([])
        var inboxCount: Result<Int, Failure> = .success(0)
        /// Whether the requests for areas and custom fields end as those of a canceled task.
        var isCanceled = false
        /// How often somebody has asked for the inventories and for the default.
        var listRequests = 0
        var defaultRequests = 0
        /// Run before the next answer with the inventories and with the default.
        var beforeList: (@Sendable () async -> Void)?
        var beforeDefault: (@Sendable () async -> Void)?
    }

    private let answers: Mutex<Answers>

    init(_ inventories: Inventory...) {
        answers = Mutex(Answers(inventories: .success(inventories)))
    }

    var now: Answers { answers.withLock { $0 } }

    func change(_ body: (inout Answers) -> Void) { answers.withLock { body(&$0) } }

    func inventories() async throws -> [Inventory] {
        let (answer, wait) = answers.withLock { answers in
            answers.listRequests += 1
            defer { answers.beforeList = nil }
            return (answers.inventories, answers.beforeList)
        }
        await wait?()
        return try answer.get()
    }

    func defaultInventory() async throws -> Inventory.ID? {
        let (answer, wait) = answers.withLock { answers in
            answers.defaultRequests += 1
            defer { answers.beforeDefault = nil }
            return (answers.preferred, answers.beforeDefault)
        }
        await wait?()
        return try answer.get()
    }

    private func unlessCanceled<Value>(_ answer: (Answers) -> Result<Value, Failure>) throws -> Value {
        let now = now
        if now.isCanceled { throw CancellationError() }
        return try answer(now).get()
    }

    func create(_ inventory: NewInventory) async throws -> Inventory { throw Failure.unexpected }
    func invitation(_ token: String) async throws -> Invitation { try now.invitation.get() }
    func accept(invitation token: String) async throws -> Inventory.ID { throw Failure.unexpected }
    func locations(of inventory: Inventory) async throws -> [Location] { try now.locations.get() }
    func areas(of inventory: Inventory) async throws -> [Area] { try unlessCanceled(\.areas) }
    func itemTypes(of inventory: Inventory) async throws -> [ItemType] { try now.itemTypes.get() }
    func tags(of inventory: Inventory) async throws -> [ItemTag] { try now.tags.get() }
    func sellers(of inventory: Inventory) async throws -> [Seller] { [] }
    func customFields(of inventory: Inventory) async throws -> [CustomField] { try unlessCanceled(\.customFields) }
    func savedViews(of inventory: Inventory) async throws -> [SavedView] { [] }
    func inboxCount(of inventory: Inventory) async throws -> Int { try now.inboxCount.get() }
}
