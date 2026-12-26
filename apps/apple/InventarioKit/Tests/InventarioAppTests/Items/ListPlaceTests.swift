import Foundation
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct ListPlaceTests {
    private let rows = ListedItem.samples(100)
    private let place = ListPlace()
    private let list = ListForm(kind: .rows, columns: 1, isNarrowed: false, step: 72)
    private let tiles = ListForm(kind: .tiles, columns: 3, isNarrowed: false, step: 170)
    private let cards = ListForm(kind: .cards, columns: 2, isNarrowed: false, step: 142)
    private let narrow = ListForm(kind: .rows, columns: 1, isNarrowed: true, step: 72)

    /// The form is on the screen and shows these items.
    private func show(
        _ form: ListForm, _ items: Range<Int>, offset: CGFloat = 0, pressed: (Int, CGFloat)? = nil,
        at beginning: ListPlace.Beginning = .top
    ) {
        let sight = ListSight(form)
        for item in items { sight.enter(String(item)) }
        sight.offset = offset
        sight.pressed = pressed.map { (item: String($0), distance: $1) }
        place.settle(sight, at: beginning)
    }

    @Test
    func theFirstItemStaysTheFirst() {
        show(list, 40..<50)
        #expect(place.beginning(of: tiles, in: rows, opened: nil) == .item("40"))
        #expect(place.first(of: rows) == "40")
    }

    /// The first line of tiles has the item 39, too.
    @Test
    func aListThatChangesItsFormAgainAndAgainStaysThere() {
        show(list, 40..<50)
        show(tiles, 39..<51, at: .item("40"))
        #expect(place.beginning(of: list, in: rows, opened: nil) == .item("40"))
        #expect(place.first(of: rows) == "40")

        // The person scrolls, and then the first one in sight counts.
        place.held = nil
        #expect(place.beginning(of: list, in: rows, opened: nil) == .item("39"))
    }

    /// The rows of iOS 26 are in sight there.
    @Test
    func anItemUnderTheBarIsNotTheFirst() {
        show(list, 40..<50)
        place.sight.firstRow = { 42 }
        #expect(place.first(of: rows) == "42")
        #expect(place.beginning(of: tiles, in: rows, opened: nil) == .item("42"))

        // The list has no cells at this moment.
        place.sight.firstRow = { nil }
        #expect(place.first(of: rows) == "40")
    }

    @Test
    func aCoveredListKnowsItsPlace() async throws {
        show(list, 40..<50)
        place.sight.leave("40")
        try await Task.sleep(for: .milliseconds(50))
        #expect(place.first(of: rows) == "41")

        for item in 41..<50 { place.sight.leave(String(item)) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(place.first(of: rows) == "41")

        // It comes back a bit further down.
        place.sight.enter("45")
        #expect(place.sight.items == ["45"])
    }

    @Test
    func aListAtItsTopStaysThere() {
        show(list, 0..<10)
        #expect(place.beginning(of: tiles, in: rows, opened: nil) == .top)
        #expect(place.first(of: rows) == nil)
    }

    @Test
    func anOpenedItemStaysWhereItIs() {
        // The item is in the third line of cards, so two rows are above it.
        show(cards, 20..<30, offset: 1420, pressed: (25, 300))
        #expect(place.beginning(of: narrow, in: rows, opened: "25") == .item("21"))
    }

    @Test
    func anItemNearTheStartLeavesTheListAtItsTop() {
        show(cards, 0..<10, pressed: (1, 48))
        #expect(place.beginning(of: narrow, in: rows, opened: "1") == .top)
        show(cards, 0..<10, pressed: (5, 332))
        #expect(place.beginning(of: narrow, in: rows, opened: "5") == .top)
    }

    @Test
    func theWideListComesBackToItsPlace() {
        show(cards, 20..<30, offset: 1420, pressed: (25, 300))
        #expect(place.beginning(of: narrow, in: rows, opened: "25") == .item("21"))
        let wide = place.sight
        show(narrow, 21..<32)
        // The cards have left the screen.
        for item in 20..<30 { wide.leave(String(item)) }
        #expect(place.beginning(of: cards, in: rows, opened: nil) == .offset(1420))
    }

    @Test
    func anotherItemMovesTheWideList() {
        show(cards, 20..<30, offset: 1420, pressed: (25, 300))
        show(narrow, 60..<72, pressed: (65, 360))
        // Five rows are above it, which are two lines of cards.
        #expect(place.beginning(of: cards, in: rows, opened: nil) == .item("61"))
    }

    @Test
    func theItemOfAnEarlierStartComesFirst() {
        place.awaited = "70"
        #expect(place.beginning(of: list, in: rows, opened: nil) == .item("70"))
        #expect(place.first(of: rows) == "70")

        // It is gone from the server.
        place.awaited = "700"
        #expect(place.beginning(of: list, in: rows, opened: nil) == .top)
    }
}
