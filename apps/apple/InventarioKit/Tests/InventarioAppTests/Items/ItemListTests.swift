import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ItemListTests {
    private let service = StubItems(ListedItem.samples(100))

    private func list(
        _ wanted: CatalogQuery = CatalogQuery(), kept: ItemList.Kept? = nil, clock: any Clock<Duration> = HastyClock()
    ) -> ItemList {
        ItemList(wanted, kept: kept, in: .sample("home"), service: service, clock: clock)
    }

    private func load(_ list: ItemList, version: Int = 0) async {
        await list.load(ItemList.Request(query: list.query, version: version))
    }

    @Test(.timeLimit(.minutes(5)))
    func onlyLoadedItemsOfThisQueryCanBeChanged() async {
        let first = list()
        await load(first)
        first.selection.begin()
        first.selection.choose(Set(first.selectable.map(\.id)))
        #expect(first.selected.count == PageSize.scrolled)
        let kept = ItemList.kept(first.kept)
        let viewer = ItemList(kept: kept, in: .sample("home", role: .viewer), service: service)
        #expect(!viewer.selection.isActive)
        let restored = list(kept: kept)
        #expect(restored.selected.isEmpty)
        service.change { $0.items = [.sample("2"), .sample("1"), .sample("34")] }
        await load(restored)
        #expect(restored.selected.map(\.id) == ["2", "1"])
        #expect(restored.selection.ids == ["1", "2"])
        restored.change { $0.search = "other" }
        #expect(restored.selected.isEmpty)
        #expect(!restored.selection.isActive)
        #expect(restored.selectable.isEmpty)
        await load(restored)
        #expect(restored.selection.ids.isEmpty)
    }

    // MARK: - Loading

    @Test(.timeLimit(.minutes(5)))
    func onlyTypingWaits() async {
        // Its waits never end, so nothing loads after typing.
        let list = list(clock: PatientClock())
        await load(list)
        #expect(service.now.requests.count == 1)

        list.change { $0.isLent = true }
        await load(list)
        #expect(service.now.requests.count == 2)

        list.change { $0.search = "bi" }
        let typing = Task { await load(list) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(service.now.requests.count == 2)
        typing.cancel()
        await typing.value
        #expect(service.now.requests.count == 2)
    }

    /// Before the first answer, and after one that has failed.
    @Test(.timeLimit(.minutes(5)), arguments: [Failure.network, nil])
    func typingWaitsAlsoWithoutAnAnswer(failure: Failure?) async {
        let list = list(clock: PatientClock())
        service.change {
            $0.failure = failure
            $0.before = { if failure == nil { try await Task.sleep(for: .seconds(600)) } }
        }
        let first = Task { await load(list) }
        while service.now.requests.isEmpty { await Task.yield() }
        first.cancel()
        await first.value
        #expect(list.catalog.query == nil)

        list.change { $0.search = "b" }
        let typing = Task { await load(list) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(service.now.requests.count == 1)
        typing.cancel()
        await typing.value
    }

    /// The network can come back while the list loads after a pull, and then the version goes up again.
    @Test(.timeLimit(.minutes(5)))
    func theSignOfAPullGoesAwayWithALaterVersion() async {
        let list = list()
        await load(list, version: 2)
        await list.finish(1)
    }

    @Test
    func aListThatComesBackIntoSightDoesNotLoadAgain() async {
        let list = list()
        await load(list)
        await load(list)
        #expect(service.now.requests.count == 1)

        await load(list, version: 1)
        #expect(service.now.requests.count == 2)
    }

    @Test
    func aClearedSearchBringsEverythingBackWhileTheArchiveIsCounted() async {
        let list = list()
        await load(list)
        list.change { $0.search = "bicycle" }
        await load(list)

        // The view cancels the load, which counts the archive, and starts the next one.
        list.change { $0.search = "" }
        await load(list)

        #expect(service.now.requests.last?.query == CatalogQuery())
        #expect(list.catalog.query == CatalogQuery())
    }

    @Test
    func afterAFailedFilterNobodyKnowsTheNumberOfItems() async {
        let list = list()
        await load(list)
        #expect(list.total == 100)

        service.change { $0.failure = .network }
        list.change { $0.isLent = true }
        await load(list)
        #expect(list.catalog.rows?.count == 30)
        #expect(list.total == nil)
    }

    @Test
    func anotherQueryBeginsAtTheTop() {
        let list = list()
        list.change { $0.search = "a" }
        list.change { $0.search = "a" }
        #expect(list.beginnings == 1)

        list.change { $0.sort = ItemOrder.nameDescending.rawValue }
        #expect(list.beginnings == 2)
    }

    @Test
    func pagesLoadWhileTheEndIsInSight() async {
        let list = list()
        await load(list)
        await list.loadMore()
        #expect(list.catalog.rows?.count == 30)

        let sight = ListSight()
        sight.enter("25")
        list.place.settle(sight, at: .top)
        await list.loadMore()

        #expect(list.catalog.rows?.count == 60)
    }

    // MARK: - The tab

    @Test
    func aTapOnTheOpenTabClearsTheListFirst() {
        let list = list()
        list.change {
            $0.search = "a"
            $0.isLent = true
            $0.sort = ItemOrder.nameDescending.rawValue
        }

        list.returnToStart()
        #expect(list.query == CatalogQuery { $0.sort = ItemOrder.nameDescending.rawValue })
        #expect(list.returns == 0)

        list.returnToStart()
        #expect(list.returns == 1)
    }

    // MARK: - What the list was opened for

    @Test
    func theSubjectOfAListStays() {
        let list = list(CatalogQuery { $0.area = "kitchen" })
        #expect(!list.isFiltered)
        #expect(list.filterCount == 0)

        list.change {
            $0.area = "cellar"
            $0.isLent = true
        }

        #expect(list.query.area == "kitchen")
        #expect(list.isFiltered)
        #expect(list.filterCount == 1)
    }

    @Test
    func aSecondPlaceOrTagIsAFilter() {
        let place = list(CatalogQuery { $0.location = "flat" })
        #expect(place.filterCount == 0)
        place.change { $0.area = "kitchen" }
        #expect(place.filterCount == 1)

        let tag = list(CatalogQuery { $0.tags = ["work"] })
        #expect(tag.filterCount == 0)
        tag.change { $0 = $0.tagged(["work", "old"]) }
        #expect(tag.filterCount == 1)

        let archive = list(CatalogQuery { $0.isArchive = true })
        #expect(archive.filterCount == 0)
        archive.change { $0.sort = ItemOrder.nameDescending.rawValue }
        #expect(archive.filterCount == 1)
    }

    @Test
    func severalConditionsAreFilters() {
        let list = list(CatalogQuery {
            $0.type = "music"
            $0.isLent = true
        })
        #expect(list.start == CatalogQuery())
        #expect(list.filterCount == 2)
    }

    // MARK: - After the app has left the memory

    @Test
    func aListComesBackAsItWas() async {
        let first = list()
        first.change { $0.search = "bi" }
        await load(first)
        #expect(await first.catalog.loadMore())
        let sight = ListSight()
        for item in ["40", "41"] { sight.enter(item) }
        first.place.settle(sight, at: .top)
        while sight.items.isEmpty { await Task.yield() }

        let second = list(kept: ItemList.kept(first.kept))
        await load(second)

        #expect(second.query.search == "bi")
        #expect(second.catalog.rows?.count == 90)
        #expect(second.takeAwaited() == "40")
        #expect(second.takeAwaited() == nil)
    }

    @Test
    func aNewSearchComesBackWithOnePage() async throws {
        let first = list()
        await load(first)
        #expect(await first.catalog.loadMore())
        // The app ends before the server has answered.
        first.change { $0.search = "bi" }
        let kept = try #require(ItemList.kept(first.kept))
        #expect(kept.pages == 1)
    }

    /// The pages come in threes, so a list can come back a little longer than it was.
    @Test
    func aLongListKeepsItsPlaceAlsoTheSecondTime() async {
        let service = StubItems(ListedItem.samples(700))
        var kept: ItemList.Kept? = ItemList.Kept(query: CatalogQuery().text, pages: 20, item: "570")
        for _ in 0..<2 {
            let list = ItemList(kept: kept, in: .sample("home"), service: service)
            await load(list)
            #expect(list.catalog.rows?.count == 630)
            #expect(list.place.awaited == "570")
            kept = ItemList.kept(list.kept)
        }
    }

    @Test
    func aVeryLongListComesBackAtItsTop() async {
        let list = list(kept: ItemList.Kept(query: CatalogQuery().text, pages: 22, item: "640"))
        await load(list)
        #expect(list.catalog.rows?.count == 30)
        #expect(list.takeAwaited() == nil)
    }

    @Test(arguments: [nil, "", "{", "[]"])
    func anythingElseIsNoList(text: String?) {
        #expect(ItemList.kept(text) == nil)
    }
}

// MARK: - The filters above the items

extension ItemListTests {
    private func workspace() async throws -> Workspace {
        let inventories = StubInventories()
        inventories.change {
            $0.locations = .success([Location(id: "flat", name: "Flat", icon: "", description: "", address: "")])
            $0.areas = .success([Area(id: "kitchen", location: "flat", name: "Kitchen", icon: "")])
        }
        let active = try await Connections.Active.sample()
        let workspace = Workspace(
            .sample("home"), among: [.sample("home")], active: active, owner: try #require(active.owner),
            service: inventories
        )
        await workspace.loadLists()
        return workspace
    }

    @Test
    func eachChosenConditionHasAChip() async throws {
        let list = list(CatalogQuery(text: "area_id=kitchen&tags=home,old&no_photo=true&color=red&status=sold"))
        let workspace = try await workspace()
        let chips = list.chosen(in: workspace)

        #expect(chips.map(\.id) == ["area", "tag-home", "tag-old", "no_photo", "inactive", "other", "status"])
        #expect(chips.first?.text == "Kitchen")
        #expect(chips[1].next.tags == ["old"])

        // Each tap takes away one of them, and in the end the list shows everything.
        for count in (0..<chips.count).reversed() {
            list.search(try #require(list.chosen(in: workspace).first).next)
            #expect(list.chosen(in: workspace).count == count)
        }
        #expect(list.query == CatalogQuery())
    }

    @Test
    func theSubjectHasNoChip() async throws {
        let workspace = try await workspace()
        let list = list(CatalogQuery { $0.area = "kitchen" })
        #expect(list.chosen(in: workspace).isEmpty)
        #expect(workspace.name(of: list.start) == "Kitchen")
        // Nothing in an area is without a place.
        #expect(list.quick.map(\.id) == ["lent", "expiring"])
    }

    @Test
    func theQuickFilterForNoPlaceTakesThePlaceAway() {
        let list = list()
        list.change {
            $0.location = "flat"
            $0.isLent = true
        }
        let chip = list.quick.last
        #expect(chip?.id == "unassigned")
        #expect(chip?.next.isUnassigned == true)
        #expect(chip?.next.location.isEmpty == true)
        #expect(list.quick.filter(\.isOn).map(\.id) == ["lent"])
    }

    @Test
    func aResetKeepsTheSearchAndTheOrder() {
        let list = list()
        list.change {
            $0.search = "a"
            $0.sort = ItemOrder.nameDescending.rawValue
            $0.isLent = true
        }
        list.search(list.query.withoutFilters(list.start))
        #expect(!list.isFiltered)
        #expect(list.query.search == "a")
        #expect(list.query.sort == ItemOrder.nameDescending.rawValue)
    }
}
