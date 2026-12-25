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
        _ form: ListForm, _ items: Range<Int>, offset: CGFloat = 0, pressed: (Int, CGFloat)? = nil
    ) {
        let sight = ListSight(form)
        sight.items = Set(items.map(String.init))
        sight.offset = offset
        sight.pressed = pressed.map { (item: String($0), distance: $1) }
        place.settle(sight)
    }

    @Test
    func theFirstItemStaysTheFirst() {
        show(list, 40..<50)
        #expect(place.beginning(of: tiles, in: rows, opened: nil) == .item("40"))
        #expect(place.first(of: rows) == "40")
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
        wide.items = []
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
