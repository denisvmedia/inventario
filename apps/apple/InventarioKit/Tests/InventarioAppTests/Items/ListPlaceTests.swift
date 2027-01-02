import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ListPlaceTests {
    @MainActor
    @Test
    func aShortPhoneFitsTwoCardsOnlyWhenThereIsRoom() {
        var layout = FrameLayout(size: CGSize(width: 667, height: 375), isLow: true)
        let landscape = ListForm(.list, in: layout, scale: 1)
        #expect(landscape.kind == .cards)
        #expect(landscape.columns == 2)
        #expect(!layout.isWide)

        layout.size.width = 620
        let narrower = ListForm(.list, in: layout, scale: 1)
        #expect(narrower.kind == .rows)
        #expect(narrower.columns == 1)
    }

    @MainActor
    @Test
    func aPhoneKeepsAtLeastTwoTilesInLargeText() {
        let layout = FrameLayout(size: CGSize(width: 375, height: 667), isLargeText: true)
        let tiles = ListForm(.tiles, in: layout, scale: 3)
        #expect(tiles.kind == .tiles)
        #expect(tiles.columns == 2)
    }

    @MainActor
    @Test
    func aWideWindowHasLargeTilesOrRows() {
        let layout = FrameLayout(size: CGSize(width: 834, height: 1112))
        #expect(ListForm(.tiles, in: layout, scale: 1) == ListForm(kind: .squares, columns: 3))
        #expect(ListForm(.list, in: layout, scale: 1) == ListForm(kind: .rows, columns: 1))
    }

    private let rows = ListedItem.samples(100)
    private let place = ListPlace()
    private let list = ListForm(kind: .rows, columns: 1)
    private let tiles = ListForm(kind: .tiles, columns: 3)

    /// The form is on the screen and shows these items.
    private func show(
        _ form: ListForm, _ items: Range<Int>, at beginning: ListPlace.Beginning = .top
    ) async throws {
        let sight = ListSight(form)
        for item in items { sight.enter(String(item)) }
        place.settle(sight, at: beginning)
        try await turn()
    }

    /// What is in sight counts from the next turn of the run loop on.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(50)) }

    @Test
    func theFirstItemStaysTheFirst() async throws {
        try await show(list, 40..<50)
        #expect(place.beginning(in: rows) == .item("40"))
        #expect(place.first(of: rows) == "40")
    }

    /// The first line of tiles has the item 39, too.
    @Test
    func aListThatChangesItsFormAgainAndAgainStaysThere() async throws {
        try await show(list, 40..<50)
        try await show(tiles, 39..<51, at: .item("40"))
        #expect(place.beginning(in: rows) == .item("40"))
        #expect(place.first(of: rows) == "40")

        // The person scrolls, and then the first one in sight counts.
        place.hold(nil)
        #expect(place.beginning(in: rows) == .item("39"))
    }

    /// The rows of iOS 26 are in sight there.
    @Test
    func anItemUnderTheBarIsNotTheFirst() async throws {
        try await show(list, 40..<50)
        place.sight.firstRow = { 42 }
        #expect(place.first(of: rows) == "42")
        #expect(place.beginning(in: rows) == .item("42"))

        // The list has no cells at this moment.
        place.sight.firstRow = { nil }
        #expect(place.first(of: rows) == "40")
    }

    @Test
    func aCoveredListKnowsItsPlace() async throws {
        try await show(list, 40..<50)
        place.sight.leave("40")
        try await turn()
        #expect(place.first(of: rows) == "41")

        for item in 41..<50 { place.sight.leave(String(item)) }
        try await turn()
        #expect(place.first(of: rows) == "41")

        // It comes back a bit further down.
        place.sight.enter("45")
        try await turn()
        #expect(place.sight.items == ["45"])
    }

    /// Until the form for a new width is there, the old one shows other items.
    @Test
    func theItemsOfALayoutInBetweenDoNotCount() async throws {
        try await show(tiles, 40..<52)
        for item in 40..<52 { place.sight.leave(String(item)) }
        for item in 30..<36 { place.sight.enter(String(item)) }
        #expect(place.hold(in: rows) == "40")
        try await turn()
        #expect(place.beginning(in: rows) == .item("40"))

        // The list has come to its item, and another item is the first one after that.
        for item in 38..<46 { place.sight.enter(String(item)) }
        try await turn()
        for item in 30..<41 { place.sight.leave(String(item)) }
        try await turn()
        #expect(place.first(of: rows) == "41")
    }

    /// Reports get lost when a window turns, also those of items that have left.
    @Test
    func theItemsInSightReportAgain() async throws {
        try await show(tiles, 40..<52)
        let round = place.sight.round.number
        place.sight.askAgain()
        place.sight.askAgain()
        try await Task.sleep(for: .milliseconds(300))
        #expect(place.sight.round.number == round + 1)
        #expect(place.first(of: rows) == "40")

        for item in 44..<56 { place.sight.enter(String(item)) }
        try await turn()
        #expect(place.first(of: rows) == "44")
    }

    /// A window can change its form again before the first items of the last form are in sight.
    @Test
    func aFormWithoutItemsStaysWhereItBegins() async throws {
        try await show(list, 40..<50)
        try await show(tiles, 0..<0, at: .item("40"))
        #expect(place.beginning(in: rows) == .item("40"))
    }

    @Test
    func aListAtItsTopStaysThere() async throws {
        try await show(list, 0..<10)
        #expect(place.beginning(in: rows) == .top)
        #expect(place.first(of: rows) == nil)
    }

    @Test
    func theItemOfAnEarlierStartComesFirst() async throws {
        place.awaited = "70"
        #expect(place.beginning(in: rows) == .item("70"))
        #expect(place.first(of: rows) == "70")

        // It is gone from the server.
        place.awaited = "700"
        #expect(place.beginning(in: rows) == .top)
    }
}
