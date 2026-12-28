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

    func testTabsSearchReloadAndSettings() throws {
        let replacingWindow = app.state != .notRunning
        try startOnPad()
        // When XCTest replaces an already running app on iPadOS 26, the
        // first synthesized key can be lost before reaching the app. Send
        // Escape on the root list, where there is nothing to dismiss. Keep
        // the first shortcut on a cold launch and never retry a shortcut.
        if #unavailable(iOS 27), replacingWindow {
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
            reach(item("Armchair"))
        }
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
        search.typeText(XCUIKeyboardKey.delete.rawValue)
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

    func testRotatedSelectionStillAsksBeforeMovingToTrash() throws {
        try startOnPad()
        reach(item("Armchair"))
        item("Armchair").press(forDuration: 1)
        press(app.buttons["Select several"].firstMatch)
        see(button("end-selection"))
        press(item("Bicycle"))
        turn()
        let count = app.staticTexts["selected-count"].firstMatch
        wait("The list lost the selection") { count.exists && count.label == "2 selected" }
        // As in LockSteps, XCUI cannot deliver bare Delete to a non-text control.
        // ItemListTests dispatches both commands through the live responder chain.
        press(button("trash-selected"))
        see(button("confirm-trash"))
        press(button("cancel"))
        press(button("end-selection"))
        wait("The selection did not end") { !self.button("end-selection").exists }
        see(item("Armchair"))
        see(item("Bicycle"))
    }

    private func turn() {
        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app did not turn") { self.app.frame.width > self.app.frame.height }
    }
}
