import Testing

@testable import InventarioApp
@testable import InventarioCore

/// What `Home` does after the person has created or joined an inventory.
@Suite(.timeLimit(.minutes(5)))
struct NewInventoryTests {
    private let house = Inventory.sample("home")
    private let office = Inventory.sample("office")
    private let device = Device()

    /// The list was asked for before the inventory was there, and its answer comes last.
    @Test
    func aLateAnswerDoesNotTakeANewInventoryAway() async throws {
        let service = StubInventories(house, office)
        let home = try await device.home(service)
        await home.load()
        home.open(house)
        let hold = Hold()
        service.change { $0.beforeList = hold.wait }
        let late = Task { await home.load() }
        try await wait { service.now.listRequests == 2 }

        service.change { $0.inventories = .success([house, office, .sample("new")]) }
        await home.created(.sample("new"))
        hold.end()
        await late.value

        #expect(home.workspace?.inventory.id == "new")
        #expect(home.inventories.count == 3)
    }

    /// The sheet with the inventories is open while the person creates one.
    @Test
    func aNewInventoryOpensOnce() async throws {
        let service = StubInventories(house, office)
        let home = try await device.home(service)
        await home.load()
        home.open(house)
        var presentations: [Bool] = []
        home.showInventories = { presentations.append($0) }
        home.isChoosing = true
        service.change { $0.inventories = .success([house, office, .sample("new")]) }

        await home.created(.sample("new"))
        let workspace = try #require(home.workspace)
        #expect(workspace.inventory.id == "new")
        #expect(!home.isChoosing)
        #expect(presentations == [true, false])

        await home.load()
        #expect(home.workspace === workspace)
    }

    /// The creation has worked and the list has not. The person reads why, and goes on where they are.
    @Test
    func aNewInventoryWaitsForThePersonAfterAFailure() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        let workspace = try #require(home.workspace)
        service.change { $0.inventories = .failure(.network) }

        await home.created(.sample("new"))
        #expect(home.isChoosing)
        #expect(home.failure == .network)
        #expect(home.workspace === workspace)

        await home.retry()
        #expect(home.workspace === workspace)
        service.change { $0.inventories = .success([house, .sample("new")]) }
        await home.retry()
        #expect(home.workspace?.inventory.id == "new")
    }

    /// The network comes back while the person fills in a form.
    @Test
    func aNewInventoryDoesNotOpenByItselfLater() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        let workspace = try #require(home.workspace)
        service.change { $0.inventories = .failure(.network) }
        await home.created(.sample("new"))

        service.change { $0.inventories = .success([house, .sample("new")]) }
        await home.load()

        #expect(home.workspace === workspace)
        #expect(home.failure == nil)
        #expect(home.hasSeveral)
    }

    @Test
    func anInventoryThatThePersonOpensComesBeforeTheNewOne() async throws {
        let service = StubInventories(house, office)
        let home = try await device.home(service)
        await home.load()
        let hold = Hold()
        service.change {
            $0.inventories = .success([house, office, .sample("new")])
            $0.beforeList = hold.wait
        }

        let creation = Task { await home.created(.sample("new")) }
        try await wait { service.now.listRequests == 2 }
        home.open(office)
        hold.end()
        await creation.value

        #expect(home.workspace?.inventory == office)
    }

    @Test
    func theDefaultDoesNotReplaceANewInventory() async throws {
        let service = StubInventories(house, office)
        let hold = Hold()
        service.change {
            $0.preferred = .success("office")
            $0.beforeDefault = hold.wait
        }
        let home = try await device.home(service)
        let late = Task { await home.load() }
        try await wait { service.now.defaultRequests == 1 }

        service.change { $0.inventories = .failure(.network) }
        await home.created(.sample("new"))
        hold.end()
        await late.value

        #expect(home.workspace == nil)
        #expect(home.failure == .network)
    }

    // MARK: - An inventory of somebody else

    @Test
    func theListShowsAnInventoryThatThePersonHasJoined() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        #expect(!home.isChoosing)
        service.change { $0.inventories = .success([house, .sample("club", role: .viewer)]) }

        await home.joined()

        #expect(home.isChoosing)
        #expect(home.workspace?.inventory == house)
    }

    @Test
    func theFirstInventoryThatThePersonHasJoinedOpens() async throws {
        let service = StubInventories()
        let home = try await device.home(service)
        await home.load()
        service.change { $0.inventories = .success([.sample("club", role: .viewer)]) }

        await home.joined()

        #expect(home.workspace?.inventory.id == "club")
        #expect(!home.isChoosing)
    }

    @Test
    func aFailureAfterJoiningIsInSight() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        service.change { $0.inventories = .failure(.network) }

        await home.joined()

        #expect(home.isChoosing)
        #expect(home.failure == .network)
    }
}
