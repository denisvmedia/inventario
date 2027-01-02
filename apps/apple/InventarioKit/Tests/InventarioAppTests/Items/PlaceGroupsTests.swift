import Testing

@testable import InventarioApp
@testable import InventarioCore

struct PlaceGroupsTests {
    private let order = PlaceOrder(
        locations: [.sample("house"), .sample("cabin")],
        areas: [
            .sample("kitchen", in: "house"), .sample("loft", in: "cabin"), .sample("garage", in: "house"),
            .sample("cellar", in: "house")
        ]
    )

    private func groups(_ items: [ListedItem], namesLocations: Bool = true) -> [ListGroup<ListedItem>] {
        order.groups(of: items, namesLocations: namesLocations)
    }

    @Test
    func theGroupsFollowThePlacesAndKeepTheOrderOfTheirItems() {
        let found = groups([
            .sample("1", area: "loft"), .sample("2"), .sample("3", area: "garage"), .sample("4", area: "kitchen"),
            .sample("5", area: "garage")
        ])

        #expect(found.map { $0.rows.map(\.id) } == [["4"], ["3", "5"], ["1"], ["2"]])
        #expect(found.map(\.place?.kind) == [.area("kitchen"), .area("garage"), .area("loft"), .unassigned])
        // Only the first group of a location names it, and an area without items has no heading.
        #expect(found.map(\.place?.location) == ["house", nil, "cabin", nil])
    }

    @Test
    func aListOfOneLocationDoesNotNameIt() {
        let found = groups([.sample("1", area: "kitchen")], namesLocations: false)
        #expect(found.map(\.place?.location) == [nil])
    }

    @Test
    func anItemInAnAreaThatTheListsDoNotHaveIsNotUnassigned() {
        let found = groups([.sample("1", area: "attic"), .sample("2", area: "kitchen"), .sample("3")])
        #expect(found.map { $0.rows.map(\.id) } == [["2"], ["1"], ["3"]])
        #expect(found.map(\.place?.kind) == [.area("kitchen"), .unknown, .unassigned])
    }

    // MARK: - In a list

    private func list(
        _ items: [ListedItem], _ query: CatalogQuery = CatalogQuery()
    ) -> (list: ItemList, service: StubItems) {
        let service = StubItems(items)
        let list = ItemList(query, in: .sample("home"), service: service, places: { [order] in order })
        list.isGrouped = list.canGroup
        return (list, service)
    }

    private func load(_ list: ItemList) async {
        await list.load(ItemList.Request(query: list.query, version: 0))
    }

    /// Without the places every item would look misplaced.
    @Test
    func aListWaitsForThePlacesWithItsGroups() async {
        let list = ItemList(
            in: .sample("home"), service: StubItems([.sample("1", area: "kitchen")]), places: { nil }
        )
        list.isGrouped = true
        await load(list)
        #expect(list.groups?.map(\.place) == [nil])
        #expect(!list.isInGroups)
    }

    /// A page that comes later could bring an item for a group that is out of sight already.
    @Test
    func aListInGroupsLoadsAllItemsAtOnce() async {
        let areas = ["loft", "kitchen", "garage"]
        let (list, _) = list((0..<200).map { .sample("\($0)", area: areas[$0 % 3]) })

        await load(list)

        #expect(list.rows?.count == 200)
        #expect(list.groups?.count == 3)
        #expect(list.rows?.first?.id == "1")
        #expect(list.rows == list.groups?.flatMap(\.rows))
        #expect(!list.catalog.hasMore)
    }

    /// The limit counts on the first load, after the last page, after a pull and after a restart.
    @Test(arguments: [(1980, true), (1981, false), (2500, false)])
    func aVeryLongListStaysInOnePiece(count: Int, isInGroups: Bool) async {
        let items = (0..<count).map { ListedItem.sample("\($0)", area: $0 % 2 == 0 ? "loft" : "kitchen") }
        let (list, service) = list(items)
        await load(list)
        #expect(list.isInGroups == isInGroups)
        #expect(list.rows?.first?.id == (isInGroups ? "1" : "0"))
        #expect(!list.catalog.isPartly)

        while list.catalog.hasMore { _ = await list.catalog.loadMore() }
        #expect(list.rows?.count == count)
        #expect(list.isInGroups == isInGroups)

        await list.load(ItemList.Request(query: list.query, version: 1))
        #expect(list.rows?.count == count)
        #expect(list.isInGroups == isInGroups)

        let again = ItemList(
            kept: ItemList.kept(list.kept), in: .sample("home"), service: service, places: { [order] in order }
        )
        again.isGrouped = true
        await load(again)
        #expect(again.isInGroups == isInGroups)
    }

    @Test
    func withoutGroupsAListLoadsPageByPage() async {
        let (list, _) = list((0..<200).map { .sample("\($0)", area: "kitchen") })
        list.isGrouped = false

        await load(list)
        #expect(list.rows?.count == PageSize.scrolled)
        #expect(list.groups?.map(\.place) == [nil])

        // Turning the groups on brings the rest.
        list.isGrouped = true
        #expect(list.catalog.isPartly)
        await load(list)
        #expect(list.rows?.count == 200)
        #expect(list.groups?.first?.place?.kind == .area("kitchen"))
    }

    @Test
    func aListOfOneAreaHasNoGroups() async {
        let (list, _) = list([.sample("1", area: "kitchen")], CatalogQuery { $0.area = "kitchen" })
        #expect(!list.canGroup)
        await load(list)
        #expect(list.groups?.map(\.place) == [nil])
    }
}
