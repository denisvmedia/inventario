import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(1)))
struct HomeTests {
    private let house = Inventory.sample("home")
    private let office = Inventory.sample("office")
    private let device = Device()

    private func home(
        _ service: StubInventories, account: String = "one", isBorrowed: Bool = false
    ) async throws -> Home {
        let active = try await Connections.Active.sample(account: account, isBorrowed: isBorrowed)
        let account = try #require(active.account)
        return Home(active, account: account, service: service, folders: device.folders)
    }

    private func isChoosing(_ home: Home) -> Bool { if case .choosing = home.stage { true } else { false } }

    /// Leaves the app in `office`.
    private func useOffice() async throws {
        let home = try await home(StubInventories(house, office))
        await home.load()
        home.open(office)
    }

    // MARK: - The first inventory

    @Test
    func theOnlyInventoryOpens() async throws {
        let home = try await home(StubInventories(house))
        #expect(home.workspace == nil)

        await home.load()

        #expect(home.workspace?.inventory == house)
        #expect(!home.hasSeveral)
    }

    @Test
    func theLastInventoryOpensBeforeTheServerAnswers() async throws {
        try await useOffice()

        let home = try await home(StubInventories())

        #expect(home.workspace?.inventory == office)
        #expect(home.hasSeveral)
    }

    @Test
    func theFirstStartAsksForTheDefaultOnce() async throws {
        let service = StubInventories(house, office)
        service.change { $0.preferred = .success("office") }
        let home = try await home(service)

        await home.load()
        await home.load()

        #expect(home.workspace?.inventory == office)
        #expect(service.now.defaultRequests == 1)
    }

    @Test
    func anotherNameLeavesTheInventoryOpen() async throws {
        let home = try await home(StubInventories(house))
        await home.load()

        home.rename(Account(id: home.account.id, name: "Another Name", email: home.account.email))

        #expect(home.account.displayName == "Another Name")
        #expect(home.workspace?.inventory == house)
    }

    @Test
    func aPersonWithoutInventoriesGetsTheChoice() async throws {
        let home = try await home(StubInventories())

        await home.load()

        #expect(isChoosing(home))
    }

    @Test
    func theChoiceComesWhenTheOpenInventoryIsGone() async throws {
        let service = StubInventories(house, office, .sample("cabin"))
        let home = try await home(service)
        await home.load()
        home.open(office)

        service.change { $0.inventories = .success([house, .sample("cabin")]) }
        await home.load()

        #expect(isChoosing(home))
    }

    @Test
    func aFailureStaysUntilTheListIsThere() async throws {
        let service = StubInventories(house)
        service.change { $0.inventories = .failure(.network) }
        let home = try await home(service)
        await home.load()
        guard case .failed(.network) = home.stage else { return #expect(Bool(false), "\(home.stage)") }

        service.change { $0.inventories = .success([house]) }
        await home.retry()

        #expect(home.workspace?.inventory == house)
    }

    @Test
    func withoutTheServerTheRememberedInventoryStaysOpen() async throws {
        try await useOffice()
        let service = StubInventories()
        service.change { $0.inventories = .failure(.network) }
        let home = try await home(service)

        await home.load()

        #expect(home.workspace?.inventory == office)
        #expect(home.failure == .network)
    }

    // MARK: - Another inventory

    @Test
    func anotherInventoryOpensAtTheSameTab() async throws {
        let home = try await home(StubInventories(house, office))
        await home.load()
        home.open(house)
        home.navigator?.choose(.inbox)
        home.navigator?.open(.batch(id: "1"), after: Navigator.Position(tab: .inbox, depth: 0))

        home.open(office)

        #expect(home.workspace?.inventory == office)
        #expect(home.navigator?.tab == .inbox)
        #expect(home.navigator?.path(of: .inbox).isEmpty == true)
    }

    /// The list was asked for before the inventory was there, and its answer comes last.
    @Test
    func aLateAnswerDoesNotTakeANewInventoryAway() async throws {
        let service = StubInventories(house, office)
        let home = try await home(service)
        await home.load()
        home.open(house)
        let (held, open) = AsyncStream.makeStream(of: Void.self)
        service.change { $0.beforeList = { for await _ in held {} } }
        let late = Task { await home.load() }
        while service.now.listRequests < 2 { await Task.yield() }

        service.change { $0.inventories = .success([house, office, .sample("new")]) }
        await home.load(opening: "new")
        open.finish()
        await late.value

        #expect(home.workspace?.inventory.id == "new")
        #expect(home.inventories.count == 3)
    }

    /// The list after the creation can fail, or a refresh can overtake it.
    @Test
    func aNewInventoryOpensWithTheFirstListThatHasIt() async throws {
        let service = StubInventories(house)
        let home = try await home(service)
        await home.load()
        service.change { $0.inventories = .failure(.missing) }
        await home.load(opening: "new")
        #expect(home.workspace?.inventory.id == "home")

        service.change { $0.inventories = .success([house, .sample("new")]) }
        await home.load()

        #expect(home.workspace?.inventory.id == "new")
    }

    @Test
    func aNewRoleReachesTheOpenInventory() async throws {
        let service = StubInventories(house)
        let home = try await home(service)
        await home.load()
        let workspace = try #require(home.workspace)
        #expect(workspace.canWrite)

        service.change { $0.inventories = .success([.sample("home", role: .viewer)]) }
        await home.load()

        #expect(home.workspace === workspace)
        #expect(!workspace.canWrite)
    }

    // MARK: - What the device keeps

    private func leave(_ home: Home) {
        home.navigator?.open(.item(id: "1"), after: Navigator.Position(tab: .items, depth: 0))
        home.keepPlace()
    }

    @Test
    func thePlaceComesBackOnce() async throws {
        try await useOffice()
        leave(try await home(StubInventories()))

        #expect(try await home(StubInventories()).navigator?.path(of: .items) == [.item(id: "1")])
        // A page that ends the app must not end it at each start.
        #expect(try await home(StubInventories()).navigator?.path(of: .items) == [])
    }

    /// Both people have the inventory, on the same server.
    @Test
    func thePlaceOfSomebodyElseDoesNotComeBack() async throws {
        try await useOffice()
        leave(try await home(StubInventories()))

        let other = try await home(StubInventories(house, office), account: "two")
        #expect(other.workspace == nil)
        await other.load()
        #expect(isChoosing(other))
        other.open(office)

        #expect(other.navigator?.path(of: .items) == [])
    }

    /// An operator who acts as the person changes nothing that the person finds later.
    @Test
    func aBorrowedSessionLeavesNoTrace() async throws {
        let borrowed = try await home(StubInventories(house, office), isBorrowed: true)
        await borrowed.load()
        borrowed.open(office)
        leave(borrowed)

        let home = try await home(StubInventories(house, office))

        #expect(home.workspace == nil)
        #expect(home.inventories.isEmpty)
    }

    /// The operator does not see where the person was, and the person comes back there.
    @Test
    func aBorrowedSessionLeavesThePlaceOfThePerson() async throws {
        try await useOffice()
        leave(try await home(StubInventories()))

        let borrowed = try await home(StubInventories(house, office), isBorrowed: true)
        await borrowed.load()
        borrowed.open(office)
        #expect(borrowed.navigator?.path(of: .items) == [])

        #expect(try await home(StubInventories()).navigator?.path(of: .items) == [.item(id: "1")])
    }
}
