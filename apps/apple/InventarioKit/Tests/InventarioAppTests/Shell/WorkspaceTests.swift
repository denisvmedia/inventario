import Testing

@testable import InventarioApp
@testable import InventarioCore

struct WorkspaceTests {
    private let service = StubInventories()
    private let house = Location(id: "l1", name: "House", icon: "", description: "", address: "")
    private let cabin = Location(id: "l2", name: "Cabin", icon: "", description: "", address: "")
    private let kitchen = Area(id: "a1", location: "l1", name: "Kitchen", icon: "")

    private func workspace(among inventories: [Inventory] = []) async throws -> Workspace {
        let active = try await Connections.Active.sample()
        return Workspace(
            .sample("home"), among: inventories, active: active, owner: try #require(active.owner), service: service
        )
    }

    @Test
    func aListThatFailsLeavesTheOthersAlone() async throws {
        let tag = ItemTag(id: "1", slug: "warm", label: "Warm", color: nil, itemCount: 1)
        service.change {
            $0.tags = .success([tag])
            $0.inboxCount = .success(3)
        }
        let workspace = try await workspace()
        await workspace.loadLists()
        service.change {
            $0.tags = .failure(.server)
            $0.inboxCount = .success(4)
        }

        await workspace.loadLists()

        #expect(workspace.tags == [tag])
        #expect(workspace.inboxCount == 4)
    }

    /// The form of an item would delete the values of fields that it does not know.
    @Test
    func missingCustomFieldsHaveAFailure() async throws {
        service.change { $0.customFields = .failure(.server) }
        let workspace = try await workspace()
        #expect(!workspace.hasLoadedCustomFields)

        await workspace.loadLists()
        #expect(workspace.customFieldsFailure == .server)
        #expect(!workspace.hasLoadedCustomFields)

        service.change { $0.customFields = .success([]) }
        await workspace.loadLists()
        #expect(workspace.customFieldsFailure == nil)
        #expect(workspace.hasLoadedCustomFields)
    }

    /// The next load cancels the one before. That is no answer of the server.
    @Test
    func aCanceledLoadKeepsTheFailure() async throws {
        service.change {
            $0.customFields = .failure(.server)
            $0.areas = .failure(.network)
        }
        let workspace = try await workspace()
        await workspace.loadLists()

        service.change { $0.isCanceled = true }
        await workspace.loadLists()

        #expect(workspace.customFieldsFailure == .server)
        #expect(workspace.placesFailure == .network)
    }

    @Test
    func theReturnOfTheNetworkReloadsOnlyWhatWasMissed() async throws {
        let workspace = try await workspace()
        await workspace.loadLists()
        workspace.serverMayBeInReach()
        #expect(workspace.version == 0)

        workspace.missed(.server)
        workspace.serverMayBeInReach()
        #expect(workspace.version == 0)

        service.change { $0.areas = .failure(.network) }
        await workspace.loadLists()
        #expect(workspace.placesFailure == .network)
        workspace.serverMayBeInReach()
        #expect(workspace.version == 1)

        workspace.serverMayBeInReach()
        #expect(workspace.version == 1)
    }

    @Test
    func theLocationIsNamedOnlyWhenThereAreSeveral() async throws {
        service.change {
            $0.locations = .success([house])
            $0.areas = .success([kitchen])
        }
        let workspace = try await workspace()
        await workspace.loadLists()
        #expect(!workspace.hasSeveralLocations)
        #expect(workspace.name(ofArea: "a1") == "Kitchen")

        service.change { $0.locations = .success([house, cabin]) }
        await workspace.loadLists()
        #expect(workspace.name(ofArea: "a1") == "House, Kitchen")
        #expect(workspace.name(ofArea: "gone") == nil)
    }

    @Test
    func anItemMovesOnlyWhereThePersonCanWrite() async throws {
        let home = Inventory.sample("home")

        #expect(try await !workspace(among: [home]).canMoveItems)
        #expect(try await !workspace(among: [home, .sample("club", role: .viewer)]).canMoveItems)
        #expect(try await workspace(among: [home, .sample("club", role: .user)]).canMoveItems)
    }

    @Test
    func anInventoryThatThePersonHasJoinedIsAPlaceToMoveTo() async throws {
        let home = Inventory.sample("home")
        let workspace = try await workspace(among: [home])

        workspace.update(home, among: [home, .sample("club", role: .user)])
        #expect(workspace.canMoveItems)

        workspace.update(home, among: [home, .sample("club", role: .viewer)])
        #expect(!workspace.canMoveItems)
    }
}
