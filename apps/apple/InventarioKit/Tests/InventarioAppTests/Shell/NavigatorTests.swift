import Foundation
import InventarioCore
import Testing

@testable import InventarioApp

struct NavigatorTests {
    private let navigator = Navigator(nil, in: "home")
    private let root = Navigator.Page.root(.items)

    /// The page that is at `depth` in the path of the items now.
    private func page(_ depth: Int) -> Navigator.Page { .step(.items, navigator.steps(of: .items)[depth - 1]) }

    /// The sheet or the cover of now.
    private var modal: Navigator.Page { .modal(navigator.modal?.id ?? UUID()) }

    @Test
    func pageChoicesSurviveAColumnChangeButNotClosingOrRestoringThePage() {
        let labels = Route.labels(.items(["1"]))
        navigator.open(.item(id: "1"), after: root)
        navigator.open(labels, after: page(1))
        let choices = navigator.state(of: page(2), initial: 0)
        choices.value = 3

        let detail = navigator.steps(of: .items, from: 1)
        navigator.setSteps(detail, of: .items, from: 1)
        #expect(navigator.state(of: page(2), initial: 0).value == 3)
        let restored = Navigator(navigator.place(in: "home"), in: "home")
        #expect(restored.state(of: page(2), initial: 0).value == 0)

        navigator.close(page(2))
        navigator.open(labels, after: page(1))
        #expect(navigator.state(of: page(2), initial: 0).value == 0)
    }

    @Test
    func aSecondTapDoesNotOpenThePageTwice() {
        navigator.open(.item(id: "1"), after: root)
        navigator.open(.item(id: "1"), after: root)

        #expect(navigator.path(of: .items) == [.item(id: "1")])
    }

    @Test
    func aRowReplacesTheItemNextToTheList() {
        navigator.open(.item(id: "1"), after: root)
        navigator.open(.history(item: "1"), after: page(1))

        navigator.open(.item(id: "2"), after: root)

        #expect(navigator.path(of: .items) == [.item(id: "2")])
    }

    /// The person has gone to another tab while a page was at work.
    @Test
    func aPageOpensTheNextOneInItsOwnTab() {
        navigator.choose(.files)

        navigator.open(.item(id: "1"), after: root)

        #expect(navigator.tab == .files)
        #expect(navigator.path(of: .items) == [.item(id: "1")])
        #expect(navigator.path(of: .files).isEmpty)
    }

    @Test
    func closingAPageAlsoClosesWhatIsAfterIt() {
        navigator.open(.items(query: "tag=a"), after: root)
        navigator.open(.item(id: "1"), after: page(1))
        navigator.open(.history(item: "1"), after: page(2))

        navigator.close(page(2))

        #expect(navigator.path(of: .items) == [.items(query: "tag=a")])
    }

    // MARK: - Sheets and covers

    @Test
    func aPageThatOpensFromASheetClosesIt() {
        navigator.open(.item(id: "1"), after: root)
        navigator.open(.newItem(NewItem()), after: page(1))
        #expect(navigator.modal != nil)

        navigator.open(.item(id: "2"), after: modal)

        #expect(navigator.modal == nil)
        #expect(navigator.path(of: .items) == [.item(id: "1"), .item(id: "2")])
    }

    /// The viewer of the files of a place also names this place.
    @Test
    func thePageBelowACoverDoesNotOpenAgain() {
        navigator.open(.place(.area, id: "1"), after: root)
        navigator.open(.viewer(files: [], start: 0, item: nil), after: page(1))

        navigator.open(.place(.area, id: "1"), after: modal)

        #expect(navigator.modal == nil)
        #expect(navigator.path(of: .items) == [.place(.area, id: "1")])
    }

    /// The system refuses a form while the camera is still on the screen.
    @Test
    func aFormWaitsUntilTheCameraIsGone() {
        let form = Route.newItem(NewItem(area: "a1"))
        navigator.open(.scan(area: nil), after: root)

        navigator.open(form, after: modal)
        #expect(navigator.modal == nil)
        navigator.modalClosed()

        #expect(navigator.modal?.route == form)

        navigator.close(modal)
        navigator.modalClosed()
        #expect(navigator.modal == nil)
    }

    @Test
    func aClosedSheetStaysClosed() {
        navigator.open(.newItem(NewItem()), after: root)

        navigator.close(modal)
        navigator.modalClosed()

        #expect(navigator.modal == nil)
    }

    // MARK: - Pages that finish late

    /// A page has saved something and goes away. The person has gone back before the answer and has opened another one.
    @Test
    func aPageThatIsGoneClosesNoOther() {
        navigator.open(.item(id: "1"), after: root)
        let late = page(1)
        navigator.open(.item(id: "2"), after: root)

        navigator.close(late)
        navigator.open(.history(item: "1"), after: late)
        navigator.open(.editItem(id: "1"), after: late)

        #expect(navigator.path(of: .items) == [.item(id: "2")])
        #expect(navigator.modal == nil)
    }

    @Test
    func aSheetThatIsGoneClosesNoOther() {
        let form = Route.editItem(id: "1")
        navigator.open(form, after: root)
        let late = modal
        navigator.close(late)
        navigator.modalClosed()
        navigator.open(form, after: root)

        navigator.close(late)
        navigator.open(.item(id: "2"), after: late)

        #expect(navigator.modal?.route == form)
        #expect(navigator.path(of: .items).isEmpty)
    }

    /// What a page opens after its request must not take the form away that the person has opened in the meantime.
    @Test
    func aPageBelowAFormOpensNothing() {
        let form = Route.editItem(id: "1")
        navigator.open(.item(id: "1"), after: root)
        navigator.open(form, after: page(1))

        navigator.open(.history(item: "1"), after: page(1))
        navigator.open(.items(query: "a"), after: root)
        navigator.open(.scan(area: nil), after: page(1))

        #expect(navigator.modal?.route == form)
        #expect(navigator.path(of: .items) == [.item(id: "1")])
    }

    /// Between two of them there is a moment without any.
    @Test
    func aPageDoesNotTakeThePlaceOfAFormThatWaits() {
        let form = Route.newItem(NewItem(area: "a1"))
        navigator.open(.scan(area: nil), after: root)
        navigator.open(form, after: modal)

        navigator.open(.item(id: "1"), after: root)
        navigator.open(.editItem(id: "1"), after: root)
        navigator.modalClosed()

        #expect(navigator.modal?.route == form)
        #expect(navigator.path(of: .items).isEmpty)
    }

    @Test
    func aRootStays() {
        navigator.open(.item(id: "1"), after: root)

        navigator.close(root)

        #expect(navigator.path(of: .items) == [.item(id: "1")])
    }

    // MARK: - Tabs

    @Test
    func aTapOnTheOpenTabLeadsToItsRootAndThenTellsIt() {
        navigator.open(.item(id: "1"), after: root)

        navigator.choose(.items)
        #expect(navigator.path(of: .items).isEmpty)
        #expect(navigator.returns[.items] == nil)

        navigator.choose(.items)
        #expect(navigator.returns[.items] == 1)
    }

    @Test
    func eachTabKeepsItsPath() {
        navigator.open(.item(id: "1"), after: root)

        navigator.choose(.files)
        navigator.choose(.items)

        #expect(navigator.path(of: .items) == [.item(id: "1")])
    }

    // MARK: - An item next to its list

    @Test(arguments: [
        (AppTab.items, [Route.item(id: "1"), .history(item: "1")], 0 as Int?),
        (.items, [.items(query: "a"), .item(id: "1")], 1),
        (.places, [.place(.area, id: "a"), .items(query: "a"), .item(id: "1")], 2),
        // Neither a place nor another tab has an item list next to which the item could stand.
        (.places, [.place(.area, id: "a"), .item(id: "1")], nil), (.inbox, [.item(id: "1")], nil),
        (.items, [.items(query: "a")], nil), (.items, [.settings], nil)
    ])
    func onlyAnItemFromAnItemListStandsNextToIt(tab: AppTab, path: [Route], position: Int?) {
        let place = Navigator.Place(inventory: "home", tab: tab, paths: [tab: path])

        #expect(Navigator(place, in: "home").itemBesideList(of: tab) == position)
    }

    /// The list and the card each have a navigation stack, and both show one path.
    @Test
    func twoStacksShareOnePath() {
        let path: [Route] = [.items(query: "a"), .item(id: "1"), .history(item: "1")]
        let navigator = Navigator(Navigator.Place(inventory: "home", tab: .items, paths: [.items: path]), in: "home")
        #expect(navigator.steps(of: .items, to: 1).map(\.route) == [path[0]])
        #expect(navigator.steps(of: .items, from: 2).map(\.depth) == [3])

        // A stack reports its own part also when nothing has changed.
        navigator.setSteps(navigator.steps(of: .items, to: 1), of: .items, to: 1)
        #expect(navigator.path(of: .items) == path)
        // A swipe back in the card.
        navigator.setSteps([], of: .items, from: 2)
        #expect(navigator.path(of: .items) == Array(path.prefix(2)))
        // A swipe back in the list takes the item away, too.
        navigator.setSteps([], of: .items, to: 1)
        #expect(navigator.path(of: .items).isEmpty)
    }

    // MARK: - The place that comes back

    @Test
    func aCoverDoesNotComeBack() {
        navigator.open(.item(id: "1"), after: root)
        navigator.open(.viewer(files: [], start: 0, item: "1"), after: page(1))

        let next = Navigator(navigator.place(in: "home"), in: "home")

        #expect(next.modal == nil)
        #expect(next.path(of: .items) == [.item(id: "1")])
    }

    /// It would ask for the PIN right after the lock screen.
    @Test
    func thePageOfTheLockDoesNotComeBack() {
        navigator.open(.settings, after: root)
        navigator.open(.appLock, after: page(1))
        #expect(navigator.path(of: .items) == [.settings, .appLock])

        let next = Navigator(navigator.place(in: "home"), in: "home")

        #expect(next.path(of: .items) == [.settings])
    }

    /// The device knows which form was open, also when the app had no time to keep its place.
    @Test
    func aFormThatIsStillOpenIsOverThePath() {
        let form = Route.editItem(id: "1")
        navigator.open(.item(id: "1"), after: root)

        let next = Navigator(navigator.place(in: "home"), in: "home", form: form)
        #expect(next.modal?.route == form)
        #expect(next.path(of: .items) == [.item(id: "1")])
        #expect(Navigator(nil, in: "home", form: form).modal?.route == form)
        #expect(Navigator(nil, in: "home", form: form).path(of: .items) == [.item(id: "1")])
        #expect(Navigator(nil, in: "home", form: .newItem(NewItem())).path(of: .items).isEmpty)
    }

    @Test
    func aFormCanLeadToTheRootOfAnotherTab() {
        navigator.open(.newItem(NewItem()), after: root)
        let form = modal
        navigator.close(form, for: .inbox)

        #expect(navigator.modal == nil)
        #expect(navigator.tab == .inbox)
        #expect(navigator.path(of: .inbox).isEmpty)

        // The request of a form that is gone changes nothing.
        navigator.choose(.files)
        navigator.close(form, for: .inbox)
        #expect(navigator.tab == .files)
    }

    @Test
    func inAnotherInventoryOnlyTheTabStays() {
        let place = Navigator.Place(
            inventory: "home", tab: .files, paths: [.items: [.item(id: "1")]]
        )

        let navigator = Navigator(place, in: "office")

        #expect(navigator.tab == .files)
        #expect(navigator.path(of: .items).isEmpty)
        #expect(navigator.modal == nil)
    }

    @Test
    func aPathSurvivesTheFormOnTheDevice() throws {
        let path: [Route] = [
            .items(query: "tag=a"), .item(id: "1"), .place(.location, id: "2"), .labels(.areas(["3"])),
            .insurance(.location("4")), .batch(id: "5"), .draft(id: "6"), .settings,
            .newItem(NewItem(area: "a1", files: Handover([.sample()])))
        ]
        let place = Navigator.Place(inventory: "home", tab: .places, paths: [.places: path])

        #expect(try JSONDecoder().decode(Navigator.Place.self, from: JSONEncoder().encode(place)) == place)
    }
}

// MARK: - What a page keeps

extension NavigatorTests {
    private final class List: KeptPage {
        let kept: String?

        init(_ kept: String?) { self.kept = kept }
    }

    private var list: Navigator.Page {
        .step(.items, Navigator.Step(depth: 1, route: .items(query: "tag=a")))
    }

    @Test
    func aPageGetsBackWhatItHasKept() throws {
        let (keeper, silent) = (List("query"), List(nil))
        navigator.open(.items(query: "tag=a"), after: root)
        navigator.keep(keeper, of: list)
        navigator.keep(silent, of: root)
        let place = navigator.place(in: "home")
        #expect(place.kept == [.items: [1: "query"]])
        #expect(try JSONDecoder().decode(Navigator.Place.self, from: JSONEncoder().encode(place)) == place)

        let next = Navigator(place, in: "home")
        // A page that nobody has opened yet keeps what it has.
        #expect(next.place(in: "home").kept == place.kept)
        #expect(next.takeKept(of: list) == "query")
        #expect(next.takeKept(of: list) == nil)
    }

    @Test
    func anotherPageInTheSamePlaceStartsNew() {
        let place = Navigator.Place(
            inventory: "home", tab: .items, paths: [.items: [.items(query: "tag=a")]],
            kept: [.items: [0: "root", 1: "query"]]
        )
        let navigator = Navigator(place, in: "home")
        let keeper = List("query")
        navigator.keep(keeper, of: list)

        navigator.open(.items(query: "tag=b"), after: root)

        #expect(navigator.takeKept(of: .step(.items, navigator.steps(of: .items)[0])) == nil)
        #expect(navigator.place(in: "home").kept == [.items: [0: "root"]])
        #expect(navigator.takeKept(of: root) == "root")
    }

    @Test
    func theListsOfAnotherInventoryAreForgotten() {
        let place = Navigator.Place(
            inventory: "home", tab: .items, paths: [:], kept: [.items: [0: "root"]]
        )
        #expect(Navigator(place, in: "office").takeKept(of: root) == nil)
    }
}
