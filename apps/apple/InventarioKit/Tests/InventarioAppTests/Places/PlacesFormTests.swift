import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

/// What the tab shows for the places that there are.
struct PlacesFormTests {
    private let house = Location.sample("house", "House", address: "\n  12 Long Street \nSmall Town")
    private let cabin = Location.sample("cabin", "Cabin")
    private let kitchen = Area.sample("kitchen", in: "house", "Kitchen")
    private let attic = Area.sample("attic", in: "cabin", "Attic")

    @Test
    func oneLocationHasNoLevelOfItsOwn() async throws {
        let one = try await Workspace.with([house], [kitchen])
        #expect(PlacesForm(one) == .single(.init(location: house, areas: [kitchen])))

        let two = try await Workspace.with([house, cabin], [kitchen, attic])
        #expect(
            PlacesForm(two) == .several([
                .init(location: house, areas: [kitchen]), .init(location: cabin, areas: [attic])
            ])
        )
    }

    /// Nothing says that there are no places until the server has said so.
    @Test
    func anEmptyInventoryIsNotOneThatIsStillLoading() async throws {
        let service = StubInventories()
        service.change { $0.locations = .failure(.network) }
        let workspace = try await Workspace.sample(service)
        #expect(PlacesForm(workspace) == .unknown)
        await workspace.loadLists()
        #expect(PlacesForm(workspace) == .unknown)

        service.change { $0.locations = .success([]) }
        await workspace.loadLists()
        #expect(PlacesForm(workspace) == .empty)
    }

    @Test
    func aDeletedPlaceDisappearsBeforeTheListsAreLoadedAgain() async throws {
        let workspace = try await Workspace.with([house, cabin], [kitchen, attic])

        workspace.places.delete(["cabin", "attic"])

        #expect(PlacesForm(workspace) == .single(.init(location: house, areas: [kitchen])))
    }

    // MARK: - The lines about a place

    @Test
    func aPlaceSaysHowMuchIsInIt() async throws {
        let workspace = try await Workspace.with([house, cabin], [kitchen, attic])
        let service = StubPlaces()
        service.change {
            $0.totals = .success(["house": PlaceTotal(items: 3, value: 1200), "attic": PlaceTotal(items: 1, value: 0)])
        }
        await workspace.places.loadTotals(workspace, service: service)

        let look = PlaceLook(house, in: workspace)
        #expect(look.count == "3 items")
        #expect(look.total == "3 items · \(Decimal(1200).money(in: "EUR"))")
        #expect(look.about == "3 items · 12 Long Street")
        // Nothing is said about a value of nothing or a place without items.
        #expect(PlaceLook(attic, in: workspace).total == "1 item")
        #expect(PlaceLook(kitchen, in: workspace).total == nil)
    }

    @Test
    func anAreaNamesItsLocationOnlyWhenThereAreSeveral() async throws {
        let two = try await Workspace.with([house, cabin], [kitchen])
        #expect(PlaceLook(kitchen, in: two).about == "House")

        let one = try await Workspace.with([house], [kitchen])
        #expect(PlaceLook(kitchen, in: one).about == nil)
        #expect(PlaceLook(cabin, in: one).about == nil)
    }

    // MARK: - The totals

    @Test
    func theTotalsAreLoadedOnceForEachVersion() async throws {
        let workspace = try await Workspace.with([house])
        let service = StubPlaces()
        service.change { $0.totals = .success(["house": PlaceTotal(items: 1, value: 1)]) }

        await workspace.places.loadTotals(workspace, service: service)
        await workspace.places.loadTotals(workspace, service: service)
        #expect(service.now.totalRequests == 1)

        // The old ones are better than none.
        service.change { $0.totals = .failure(.network) }
        workspace.reload()
        await workspace.places.loadTotals(workspace, service: service)
        #expect(service.now.totalRequests == 2)
        #expect(workspace.places.totals["house"]?.items == 1)
        #expect(workspace.isWaitingForNetwork)
    }
}
