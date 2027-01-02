import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

@Suite(.timeLimit(.minutes(5)))
struct HomeTests {
    private let house = Inventory.sample("home")
    private let office = Inventory.sample("office")
    private let device = Device()

    private func isChoosing(_ home: Home) -> Bool { if case .choosing = home.stage { true } else { false } }

    /// Leaves the app in `office`.
    private func useOffice() async throws {
        let home = try await device.home(StubInventories(house, office))
        await home.load()
        home.open(office)
    }

    // MARK: - The first inventory

    @Test
    func theOnlyInventoryOpens() async throws {
        let home = try await device.home(StubInventories(house))
        #expect(home.workspace == nil)

        await home.load()

        #expect(home.workspace?.inventory == house)
        #expect(!home.hasSeveral)
    }

    @Test
    func theLastInventoryOpensBeforeTheServerAnswers() async throws {
        try await useOffice()

        let home = try await device.home(StubInventories())

        #expect(home.workspace?.inventory == office)
        #expect(home.hasSeveral)
    }

    @Test
    func theFirstStartAsksForTheDefaultOnce() async throws {
        let service = StubInventories(house, office)
        service.change { $0.preferred = .success("office") }
        let home = try await device.home(service)

        await home.load()
        await home.load()

        #expect(home.workspace?.inventory == office)
        #expect(service.now.defaultRequests == 1)
    }

    @Test
    func anotherNameLeavesTheInventoryOpen() async throws {
        let home = try await device.home(StubInventories(house))
        await home.load()

        home.rename(Account(id: home.account.id, name: "Another Name", email: home.account.email))

        #expect(home.account.displayName == "Another Name")
        #expect(home.workspace?.inventory == house)
    }

    @Test
    func aPersonWithoutInventoriesGetsTheChoice() async throws {
        let home = try await device.home(StubInventories())

        await home.load()

        #expect(isChoosing(home))
    }

    @Test
    func theChoiceComesWhenTheOpenInventoryIsGone() async throws {
        let service = StubInventories(house, office, .sample("cabin"))
        let home = try await device.home(service)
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
        let home = try await device.home(service)
        await home.load()
        #expect(isChoosing(home))
        #expect(home.failure == .network)

        service.change { $0.inventories = .success([house]) }
        await home.retry()

        #expect(home.workspace?.inventory == house)
        #expect(home.failure == nil)
    }

    /// The person can open one of those that are known.
    @Test
    func aFailureHidesNoInventory() async throws {
        let service = StubInventories(house, office)
        service.change { $0.preferred = .failure(.server) }
        let home = try await device.home(service)

        await home.load()
        #expect(isChoosing(home))
        #expect(home.inventories == [house, office])
        #expect(home.failure == .server)

        service.change { $0.inventories = .failure(.network) }
        await home.load()
        #expect(isChoosing(home))
        #expect(home.inventories == [house, office])
        #expect(home.failure == .network)
    }

    /// The question for the default is slow, and the person does not wait.
    @Test(arguments: [Result<Inventory.ID?, Failure>.success("office"), .failure(.network)])
    func theDefaultDoesNotReplaceTheChoiceOfThePerson(answer: Result<Inventory.ID?, Failure>) async throws {
        let service = StubInventories(house, office)
        service.change { $0.preferred = .failure(.server) }
        let home = try await device.home(service)
        await home.load()
        let hold = Hold()
        service.change {
            $0.preferred = answer
            $0.beforeDefault = hold.wait
        }

        let late = Task { await home.retry() }
        try await wait { service.now.defaultRequests == 2 }
        home.open(house)
        hold.end()
        await late.value

        #expect(home.workspace?.inventory == house)
        #expect(home.failure == nil)
    }

    @Test
    func theReturnOfTheNetworkBringsTheList() async throws {
        let service = StubInventories(house)
        service.change { $0.inventories = .failure(.server) }
        let home = try await device.home(service)
        await home.load()
        home.serverMayBeInReach()
        #expect(!home.isWaiting)

        service.change { $0.inventories = .failure(.network) }
        await home.load()
        service.change { $0.inventories = .success([house]) }
        home.serverMayBeInReach()
        try await wait { service.now.listRequests == 3 && !home.isWaiting }

        #expect(home.workspace?.inventory == house)
    }

    /// `HomeView` loads the list again with each new version of the open inventory.
    @Test
    func theReturnOfTheNetworkReloadsAnOpenInventory() async throws {
        try await useOffice()
        let service = StubInventories()
        service.change { $0.inventories = .failure(.network) }
        let home = try await device.home(service)
        await home.load()

        home.serverMayBeInReach()

        #expect(home.workspace?.version == 1)
    }

    @Test
    func withoutTheServerTheRememberedInventoryStaysOpen() async throws {
        try await useOffice()
        let service = StubInventories()
        service.change { $0.inventories = .failure(.network) }
        let home = try await device.home(service)

        await home.load()

        #expect(home.workspace?.inventory == office)
        #expect(home.failure == .network)
    }

    // MARK: - Another inventory

    @Test
    func anotherInventoryOpensAtTheSameTab() async throws {
        let home = try await device.home(StubInventories(house, office))
        await home.load()
        home.open(house)
        home.navigator?.choose(.inbox)
        home.navigator?.open(.batch(id: "1"), after: .root(.inbox))

        home.open(office)

        #expect(home.workspace?.inventory == office)
        #expect(home.navigator?.tab == .inbox)
        #expect(home.navigator?.path(of: .inbox).isEmpty == true)
    }

    /// Every page of a wide window has the account button.
    @Test
    func theWayBackFromTheSettingsLeadsToThePageOfThePerson() async throws {
        let home = try await device.home(StubInventories(house, office))
        await home.load()
        home.open(house)
        let navigator = try #require(home.navigator)
        navigator.open(.item(id: "1"), after: .root(.items))

        home.openSettings()
        #expect(navigator.path(of: .items) == [.item(id: "1"), .settings])

        // From a page of the settings the button leads back to them.
        navigator.open(.account, after: .step(.items, .init(depth: 2, route: .settings)))
        home.openSettings()
        #expect(navigator.path(of: .items) == [.item(id: "1"), .settings])
    }

    @Test
    func theWayBackFromTheCopiesLeadsToThePageOfThePerson() async throws {
        let home = try await device.home(StubInventories(house, office))
        await home.load()
        home.open(house)
        let navigator = try #require(home.navigator)
        navigator.choose(.places)
        navigator.open(.items(query: "area=1"), after: .root(.places))

        home.openCopies()

        #expect(navigator.path(of: .places) == [.items(query: "area=1"), .personalExport])
    }

    @Test
    func aNewRoleReachesTheOpenInventory() async throws {
        let service = StubInventories(house)
        let home = try await device.home(service)
        await home.load()
        let workspace = try #require(home.workspace)
        #expect(workspace.canWrite)

        service.change { $0.inventories = .success([.sample("home", role: .viewer)]) }
        await home.load()

        #expect(home.workspace === workspace)
        #expect(!workspace.canWrite)
    }
}

// MARK: - What the device keeps

extension HomeTests {
    private func leave(_ home: Home, at item: String = "1") {
        home.navigator?.open(.item(id: item), after: .root(.items))
        home.keepPlace()
    }

    @Test
    func thePlaceComesBackOnce() async throws {
        try await useOffice()
        leave(try await device.home(StubInventories()))

        #expect(try await device.home(StubInventories()).navigator?.path(of: .items) == [.item(id: "1")])
        // A page that ends the app must not end it at each start.
        #expect(try await device.home(StubInventories()).navigator?.path(of: .items) == [])
    }

    /// Both people have the inventory, on the same server.
    @Test
    func thePlaceOfSomebodyElseDoesNotComeBack() async throws {
        try await useOffice()
        leave(try await device.home(StubInventories()))

        let other = try await device.home(StubInventories(house, office), account: "two")
        #expect(other.workspace == nil)
        await other.load()
        #expect(isChoosing(other))
        other.open(office)

        #expect(other.navigator?.path(of: .items) == [])
    }

    // MARK: - An open form

    /// Leaves a form for an item open in `inventory`, as a page of the app does.
    private func openForm(of item: Item.ID, in inventory: Inventory, account: String = "one") async throws {
        let store = FormStore(device.folders, of: DataOwner(scope: "scope", account: account))
        let subject = ItemForm.Subject.item(item)
        let form = ItemForm(new: UUID(), currency: "EUR")
        try await store.copy(of: subject, in: inventory.id).store(form, FormView())
    }

    /// The app has had no time to keep the place of the person.
    @Test
    func anOpenFormComesBack() async throws {
        try await useOffice()
        try await openForm(of: "1", in: office)

        let home = try await device.home(StubInventories())

        #expect(home.navigator?.modal?.route == .editItem(id: "1"))
    }

    @Test
    func anOpenFormWaitsForItsInventory() async throws {
        try await useOffice()
        try await openForm(of: "1", in: house)

        let home = try await device.home(StubInventories(house, office))
        #expect(home.workspace?.inventory == office)
        #expect(home.navigator?.modal == nil)
        home.open(house)

        #expect(home.navigator?.modal?.route == .editItem(id: "1"))
    }

    @Test
    func theFormOfSomebodyElseDoesNotComeBack() async throws {
        try await useOffice()
        try await openForm(of: "1", in: office, account: "two")

        #expect(try await device.home(StubInventories()).navigator?.modal == nil)
    }

    @Test
    func aPersonWhoMayOnlyLookNowGetsNoForm() async throws {
        let library = Inventory.sample("library", role: .viewer)
        try await openForm(of: "1", in: library)
        let home = try await device.home(StubInventories(library))
        await home.load()

        #expect(home.workspace?.inventory == library)
        #expect(home.navigator?.modal == nil)
    }

    /// An operator who acts as the person changes nothing that the person finds later.
    @Test
    func aBorrowedSessionLeavesNoTrace() async throws {
        let borrowed = try await device.home(StubInventories(house, office), isBorrowed: true)
        await borrowed.load()
        borrowed.open(office)

        let home = try await device.home(StubInventories(house, office))

        #expect(home.workspace == nil)
        #expect(home.inventories.isEmpty)
    }

    /// The operator does not see where the person was, and the person comes back there, and not where the operator was.
    @Test
    func aBorrowedSessionLeavesThePlaceOfThePerson() async throws {
        try await useOffice()
        leave(try await device.home(StubInventories()))

        let borrowed = try await device.home(StubInventories(house, office), isBorrowed: true)
        await borrowed.load()
        borrowed.open(office)
        #expect(borrowed.navigator?.path(of: .items) == [])
        leave(borrowed, at: "2")

        #expect(try await device.home(StubInventories()).navigator?.path(of: .items) == [.item(id: "1")])
    }
}
