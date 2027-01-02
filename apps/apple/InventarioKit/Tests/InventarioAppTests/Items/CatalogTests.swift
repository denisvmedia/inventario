import Testing

@testable import InventarioApp
@testable import InventarioCore

struct CatalogTests {
    private let service = StubItems(ListedItem.samples(100))
    private let query = CatalogQuery()

    private func catalog(pages: Int = 1) -> Catalog {
        Catalog(.sample("home"), service: service, pages: pages)
    }

    /// Lets other tasks run until `isMet` is true.
    private func wait(until isMet: () -> Bool) async throws {
        for _ in 0..<2000 where !isMet() { try await Task.sleep(for: .milliseconds(5)) }
        try #require(isMet())
    }

    @Test
    func aPageHasThirtyItemsAndTheNextOneFollows() async {
        let catalog = catalog()
        await catalog.load(query)
        #expect(catalog.rows?.count == 30)
        #expect(catalog.total == 100)
        #expect(catalog.tail == Set((20..<30).map(String.init)))

        #expect(await catalog.loadMore())

        #expect(catalog.rows?.map(\.id) == (0..<60).map(String.init))
        #expect(service.now.requests == [1, 2].map { StubItems.Request(query: query, page: $0, size: 30) })
    }

    @Test
    func theLastPageEndsTheList() async {
        service.change { $0.items = ListedItem.samples(31) }
        let catalog = catalog()
        await catalog.load(query)
        #expect(await catalog.loadMore())

        #expect(!catalog.hasMore)
        #expect(catalog.tail.isEmpty)
        #expect(await !catalog.loadMore())
    }

    @Test
    func aReloadKeepsTheRowsAndTheLength() async throws {
        let catalog = catalog()
        await catalog.load(query)
        #expect(await catalog.loadMore())
        let gate = Gate()
        service.change {
            $0.items = ListedItem.samples(100).reversed()
            $0.before = { await gate.wait() }
        }

        let reload = Task { await catalog.load(query) }
        try await wait { catalog.isLoading }
        #expect(catalog.rows?.first?.id == "0")
        #expect(catalog.rows?.count == 60)
        gate.open()
        await reload.value

        // Three pages come in one request.
        #expect(catalog.rows?.first?.id == "99")
        #expect(catalog.rows?.count == 90)
        #expect(service.now.requests.last == StubItems.Request(query: query, page: 1, size: 90))
    }

    @Test
    func aListOfEarlierComesBackWithItsPages() async {
        let catalog = catalog(pages: 2)
        await catalog.load(query)
        #expect(catalog.rows?.count == 90)

        // Another query starts with one page.
        await catalog.load(CatalogQuery { $0.isLent = true })
        #expect(catalog.rows?.count == 30)
    }

    @Test
    func onlyTheListOfEarlierComesBackWithItsPages() async {
        let catalog = catalog(pages: 3)
        service.change { $0.failure = .network }
        await catalog.load(query)
        // It is still the list of earlier when it loads again.
        await catalog.load(query)
        #expect(service.now.requests.map(\.size) == [90, 90])

        // Another query has no pages of earlier, neither at first nor after a failure.
        let other = CatalogQuery { $0.search = "a" }
        await catalog.load(other)
        await catalog.load(other)
        #expect(service.now.requests.map(\.size) == [90, 90, 30, 30])
    }

    @Test
    func aCanceledLoadLeavesTheNextOneAlone() async throws {
        let catalog = catalog()
        let (first, second) = (Gate(), Gate())
        service.change { $0.before = { await first.wait() } }
        let canceled = Task { await catalog.load(query) }
        try await wait { service.now.requests.count == 1 }
        service.change { $0.before = { await second.wait() } }
        canceled.cancel()
        let next = Task { await catalog.load(CatalogQuery { $0.search = "a" }) }
        try await wait { service.now.requests.count == 2 }

        first.open()
        await canceled.value
        #expect(catalog.isLoading)
        #expect(catalog.rows == nil)

        second.open()
        await next.value
        #expect(!catalog.isLoading)
        #expect(catalog.query?.search == "a")
    }

    @Test
    func aPageOfAnEarlierQueryIsDropped() async throws {
        let catalog = catalog()
        await catalog.load(query)
        let gate = Gate()
        service.change { $0.before = { await gate.wait() } }
        let more = Task { await catalog.loadMore() }
        try await wait { service.now.requests.count == 2 }

        await catalog.load(CatalogQuery { $0.isLent = true })
        // The new list can grow while the page of the old one is still on its way.
        #expect(await catalog.loadMore())
        gate.open()

        #expect(await !more.value)
        #expect(catalog.rows?.count == 60)
        #expect(catalog.pages == 2)
    }

    /// The task of a view ends when the rows change, and the next one finds a page on its way.
    @Test
    func aPageArrivesAlsoWhenNobodyWaitsForIt() async throws {
        let catalog = catalog()
        await catalog.load(query)
        let gate = Gate()
        service.change { $0.before = { await gate.wait() } }
        let more = Task { await catalog.loadMore() }
        try await wait { service.now.requests.count == 2 }

        more.cancel()
        gate.open()

        #expect(await more.value)
        #expect(catalog.rows?.count == 60)
        #expect(catalog.nextFailure == nil)
    }

    @Test
    func anItemThatMovesToTheNextPageAppearsOnce() async {
        let catalog = catalog()
        await catalog.load(query)
        service.change { $0.items = [.sample("new")] + ListedItem.samples(100) }

        #expect(await catalog.loadMore())

        #expect(catalog.rows?.count == 59)
        #expect(Set(catalog.rows?.map(\.id) ?? []).count == 59)
    }

    @Test
    func aNextPageThatFailsKeepsTheRows() async {
        let catalog = catalog()
        await catalog.load(query)
        service.change { $0.failure = .network }
        #expect(await !catalog.loadMore())
        #expect(catalog.nextFailure == .network)
        #expect(catalog.failure == nil)
        #expect(catalog.rows?.count == 30)

        service.change { $0.failure = nil }
        #expect(await catalog.loadMore())
        #expect(catalog.nextFailure == nil)
    }

    @Test
    func aReloadThatFailsKeepsTheRows() async {
        let catalog = catalog()
        await catalog.load(query)
        service.change { $0.failure = .network }

        await catalog.load(query)

        #expect(catalog.failure == .network)
        #expect(!catalog.isLoading)
        #expect(catalog.rows?.count == 30)
    }

    // MARK: - What comes after the rows

    @Test
    func theLoansOfAllRowsAreAskedInParts() async {
        service.change { $0.activity = .success(["5": .init(isLent: true, isInService: false)]) }
        let catalog = catalog(pages: 2)

        await catalog.load(query)

        #expect(service.now.activityRequests.map(\.count) == [30, 30, 30])
        #expect(catalog.activity == ["5": .init(isLent: true, isInService: false)])
    }

    @Test
    func aPageKeepsItsLoansWhenThoseOfAReloadComeLater() async throws {
        let lent = ItemActivity(isLent: true)
        service.change { $0.activity = .success(["5": lent]) }
        let catalog = catalog()
        await catalog.load(query)
        #expect(catalog.activity == ["5": lent])

        let gate = Gate()
        service.change {
            $0.activity = .success(["5": ItemActivity(), "35": lent])
            $0.beforeActivity = { await gate.wait() }
        }
        let reload = Task { await catalog.load(query) }
        try await wait { service.now.activityRequests.count == 2 }
        #expect(await catalog.loadMore())
        try await wait { catalog.activity["35"] == lent }
        gate.open()
        await reload.value

        #expect(catalog.activity == ["5": ItemActivity(), "35": lent])
    }

    /// Somebody can have brought the item back in the meantime. Saying nothing is better than saying that it is away.
    @Test
    func aPartOfTheLoansThatFailsKeepsNoOldAnswer() async {
        let lent = ItemActivity(isLent: true)
        service.change { $0.activity = .success(["5": lent]) }
        let catalog = catalog()
        await catalog.load(query)
        #expect(catalog.activity["5"] == lent)

        service.change { $0.activity = .failure(.network) }
        await catalog.load(query)
        #expect(catalog.activity["5"] == nil)
    }

    /// The person has opened an item, and the page of the list is covered before the answer is there.
    @Test
    func detailsThatWereCanceledComeLaterWithoutTheRows() async throws {
        let lent = ItemActivity(isLent: true)
        let gate = Gate()
        service.change {
            $0.activity = .success(["5": lent])
            $0.beforeActivity = { await gate.wait() }
        }
        let list = ItemList(in: .sample("home"), service: service)
        let request = ItemList.Request(query: list.query, version: 0)
        let first = Task { await list.load(request) }
        try await wait { service.now.activityRequests.count == 1 }
        first.cancel()
        gate.open()
        await first.value
        let asked = service.now.requests.count

        await list.load(request)
        #expect(list.catalog.activity["5"] == lent)
        #expect(service.now.requests.count == asked)
    }

    @Test
    func withoutTheLoansTheListIsComplete() async {
        service.change { $0.activity = .failure(.network) }
        let catalog = catalog()

        await catalog.load(query)

        #expect(catalog.rows?.count == 30)
        #expect(catalog.failure == nil)
    }

    @Test
    func theArchiveIsCountedForTheSameQuery() async {
        service.change { $0.archived = .success(4) }
        let catalog = catalog()
        await catalog.load(query)
        #expect(catalog.archived == 4)

        // The archive has no archive.
        await catalog.load(CatalogQuery { $0.isArchive = true })
        #expect(catalog.archived == 0)
    }

    @Test
    func aFailedCountLeavesTheListAndTheWayToTheArchive() async {
        service.change { $0.archived = .failure(.network) }
        let catalog = catalog()

        await catalog.load(query)

        #expect(catalog.archived == 0)
        #expect(catalog.failure == nil)
        #expect(catalog.query?.archive != nil)
    }
}
