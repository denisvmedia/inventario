import SwiftUI
import Testing

@testable import InventarioApp
@testable import InventarioCore

struct SelectionTests {
    @Test
    func aRowIsMarkedOnlyWhileSomebodySelects() {
        let selection = Selection()
        #expect(selection.mark(of: "1") == nil)
        selection.begin(with: "1")
        selection.toggle("2")
        #expect(selection.mark(of: "1") == true)
        #expect(selection.mark(of: "3") == false)
        selection.toggle("1")
        #expect(selection.ids == ["2"])
        selection.keep(only: ["1", "3"])
        #expect(selection.ids.isEmpty)
        #expect(selection.isActive)
        selection.begin(with: "3")
        selection.end()
        #expect(selection.ids.isEmpty)
        #expect(!selection.isActive)
    }

    /// The system begins a selection with two fingers on a list.
    @Test
    func aListCanBeginAndEndIt() {
        let selection = Selection()
        selection.editMode.wrappedValue = .active
        selection.ofList.wrappedValue = ["1", "2"]
        #expect(selection.isActive)
        #expect(selection.ids == ["1", "2"])
        #expect(selection.editMode.wrappedValue == .active)
        selection.editMode.wrappedValue = .inactive
        #expect(selection.ids.isEmpty)
    }

    @Test
    func aTagIsAddedThenTakenAwayThenLeftAlone() {
        var changes = TagChanges()
        #expect(changes.isEmpty)
        changes.toggle("a")
        #expect(changes.added == ["a"])
        changes.toggle("a")
        #expect(changes.added.isEmpty)
        #expect(changes.removed == ["a"])
        // Typing its name means that it is wanted.
        changes.add("a")
        #expect(changes.added == ["a"])
        #expect(changes.removed.isEmpty)
        changes.toggle("a")
        changes.toggle("a")
        #expect(changes.isEmpty)
    }

    @Test(arguments: [("receipt", "receipt"), (" RECEIPT ", "receipt"), ("Other", "Other"), ("new", "New"), (" ", nil)])
    func aTypedTagIsTheOneThatIsThere(typed: String, expected: String?) {
        let tags = [ItemTag.sample("receipt", "Receipt")]
        #expect(tags.tag(typed: typed, among: ["New"]) == expected)
    }
}
