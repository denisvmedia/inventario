import Testing

@testable import InventarioApp
@testable import InventarioCore

@Suite(.timeLimit(.minutes(5)))
struct PlacePageTests {
    private let house = Location.sample("house")
    private let kitchen = Area.sample("kitchen", in: "house")

    private func page(
        _ kind: PlaceKind = .location, _ id: String = "house", kept: String? = nil, in workspace: Workspace
    ) -> PlacePage {
        PlacePage(kind, id, kept: kept, in: workspace, items: StubItems(), places: StubPlaces())
    }

    @Test
    func onlyALocationHasAreas() async throws {
        let workspace = try await Workspace.with([house], [kitchen])
        #expect(page(in: workspace).parts == [.items, .areas, .files])
        #expect(page(.area, "kitchen", in: workspace).parts == [.items, .files])
        #expect(page(in: workspace).list.query == CatalogQuery { $0.location = "house" })
        #expect(page(.area, "kitchen", in: workspace).list.query == CatalogQuery { $0.area = "kitchen" })
    }

    @Test
    func thePartAndTheSearchComeBack() async throws {
        let workspace = try await Workspace.with([house])
        let first = page(in: workspace)
        first.isSearching = true
        first.list.change { $0.search = "lamp" }
        let second = page(kept: first.kept, in: workspace)
        #expect(second.part == .items)
        #expect(second.isSearching)
        #expect(second.list.query.search == "lamp")
        second.endSearch()
        #expect(!second.isSearching)
        #expect(second.list.query.search.isEmpty)

        second.part = .files
        #expect(page(kept: second.kept, in: workspace).part == .files)
        // An area has no such part, for example after a change of what is kept.
        second.part = .areas
        #expect(page(.area, "kitchen", kept: second.kept, in: workspace).part == .items)
        #expect(page(kept: "no JSON", in: workspace).part == .items)
    }

    // MARK: - Whether there is such a place

    @Test
    func aPlaceThatIsNewerThanTheListsIsLookedForOnceMore() async throws {
        let service = StubInventories([house], [])
        let workspace = try await Workspace.sample(service)
        let page = page(.area, "kitchen", in: workspace)
        page.check(workspace)
        #expect(page.presence(in: workspace) == .loading)

        await workspace.loadLists()
        page.check(workspace)
        #expect(page.presence(in: workspace) == .loading)
        #expect(workspace.version == 1)

        service.change { $0.areas = .success([kitchen]) }
        await workspace.loadLists()
        page.check(workspace)
        #expect(page.presence(in: workspace) == .here(PlaceLook(kitchen, in: workspace)))
        #expect(workspace.version == 1)
    }

    @Test
    func aPlaceThatIsNotThereAfterASecondLookIsGone() async throws {
        let workspace = try await Workspace.with([house])
        let page = page(.area, "kitchen", in: workspace)
        page.check(workspace)
        #expect(page.presence(in: workspace) == .loading)

        await workspace.loadLists()
        page.check(workspace)

        #expect(page.presence(in: workspace) == .gone)
        #expect(workspace.version == 1)
    }

    @Test
    func aPlaceThatSomebodyDeletesMeanwhileIsGone() async throws {
        let service = StubInventories([house], [kitchen])
        let workspace = try await Workspace.sample(service)
        await workspace.loadLists()
        let page = page(.area, "kitchen", in: workspace)
        page.check(workspace)
        service.change { $0.areas = .success([]) }
        workspace.reload()
        await workspace.loadLists()
        page.check(workspace)

        #expect(page.presence(in: workspace) == .gone)
        #expect(workspace.version == 1)
    }

    @Test
    func withoutAnAnswerNobodyKnowsWhetherThePlaceIsGone() async throws {
        let service = StubInventories()
        service.change { $0.areas = .failure(.network) }
        let workspace = try await Workspace.sample(service)
        await workspace.loadLists()
        let page = page(.area, "kitchen", in: workspace)
        page.check(workspace)

        #expect(page.presence(in: workspace) == .failed(.network))
        #expect(workspace.version == 0)
    }

    @Test
    func aDeletedPlaceIsGoneAtOnce() async throws {
        let workspace = try await Workspace.with([house], [kitchen])
        workspace.places.delete(["kitchen"])
        #expect(page(.area, "kitchen", in: workspace).presence(in: workspace) == .gone)
    }
}
