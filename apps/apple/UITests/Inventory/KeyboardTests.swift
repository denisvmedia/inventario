import XCTest

/// A hardware keyboard on iPad. These use the menu shortcuts even before a view has the keyboard focus.
final class KeyboardTests: AppTestCase {
    private var server: StubServer!

    private func startOnPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "The iPad menu bar needs an iPad.")
        server = try startServer()
        launch(on: server.address)
        see(item("Armchair"))
    }

    private func command(_ key: String) {
        app.typeKey(key, modifierFlags: .command)
    }

    /// SwiftUI's KeyEquivalent.delete and the iPad backspace key use U+0008.
    /// XCUIKeyboardKey.delete.rawValue sends U+007F through typeKey on iPad.
    private func pressDelete() {
        app.typeKey("\u{8}", modifierFlags: [])
    }

    func testTabsSearchReloadAndSettings() throws {
        try startOnPad()
        for (key, title) in [("2", "Places"), ("3", "Activity"), ("4", "Files"), ("5", "Inbox"), ("1", "Items")] {
            command(key)
            wait("\(title) is not selected") { self.tab(title).isSelected }
        }
        see(item("Bicycle"))
        let before = loads
        command("r")
        wait("The inventory did not reload") { self.loads > before }

        command("f")
        seeFocus(search)
        search.typeText("bikex")
        wait("The query did not reach the search field") { self.search.value as? String == "bikex" }
        pressDelete()
        wait("Delete should edit the search") { self.search.value as? String == "bike" }
        XCTAssertFalse(button("confirm-trash").exists)
        command(",")
        see(button("open-account"))
    }

    private var loads: Int {
        server.targets.filter { $0.hasPrefix("GET /api/v1/g/home/locations") }.count
    }

    func testNewItemKeepsTheEditsAndTheOpenItemWhenTheWindowTurns() throws {
        try startOnPad()
        openItem("Bicycle")
        command("n")
        let name = field("form-name")
        type("Desk lamp", into: name)
        turn()
        wait("The form lost the name") { name.exists && name.value as? String == "Desk lamp" }

        press(button("close"))
        press(button("discard"))
        let title = app.staticTexts["item-name"].firstMatch
        wait("The open item went away") { title.exists && title.label == "Bicycle" }
    }

    func testDeleteAsksBeforeMovingTheSelectionToTrash() throws {
        try startOnPad()
        reach(item("Armchair"))
        item("Armchair").press(forDuration: 1)
        press(app.buttons["Select several"].firstMatch)
        see(button("end-selection"))
        press(item("Bicycle"))
        turn()
        let count = app.staticTexts["selected-count"].firstMatch
        wait("The list lost the selection") { count.exists && count.label == "2 selected" }
        reach(button("trash-selected"))
        pressDelete()
        see(button("confirm-trash"))
        press(button("cancel"))
        reach(button("end-selection"))
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        wait("Escape did not end the selection") { !self.button("end-selection").exists }
        see(item("Armchair"))
        see(item("Bicycle"))
    }

    private func turn() {
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app did not turn") { self.app.frame.width > self.app.frame.height }
    }
}
