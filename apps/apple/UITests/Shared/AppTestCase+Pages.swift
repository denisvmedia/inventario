import XCTest

/// The ways between the pages of an open inventory.
extension AppTestCase {
    /// Opens the list of the inventories. In a wide window the name of the open one leads there, and in a narrow one
    /// the account button of a person with several.
    func openInventories() {
        seeInventory()
        let name = button("open-inventory")
        press(name.exists ? name : button("account"))
    }

    /// Opens the settings from the root of a tab, for a person with several inventories through their list.
    func openSettings() {
        press(button("account"))
        finishOpeningSettings()
    }

    func finishOpeningSettings() {
        wait("Nothing opens") { self.button("settings").exists || self.button("open-account").exists }
        if button("settings").exists { press(button("settings")) }
        see(button("open-account"))
    }

    /// A row is as wide as the list, and a card is wider than high, too. The tiles of an iPad are squares.
    func isTile(_ item: XCUIElement) -> Bool { item.exists && item.frame.height > 0.95 * item.frame.width }

    /// Chooses between "List" and "Tiles" in the filters of a list.
    func choose(shape: String) {
        press(button("filters"))
        press(app.buttons[shape].firstMatch)
        press(button("apply"))
        wait("Filters stay open") { !self.button("apply").exists }
    }

    /// The button that leads to the page before. The page of an item in a wide window has a cross instead of Back.
    var wayBack: XCUIElement {
        let close = button("close-item")
        return close.exists ? close : app.navigationBars.buttons.firstMatch
    }

    /// Goes to the page before. The tap gets lost when the question about the password comes at the same moment.
    func goBack() {
        let title = app.navigationBars.firstMatch.identifier
        press(wayBack)
        wait("The page \(title) stays") {
            if self.app.navigationBars.firstMatch.identifier != title { return true }
            if self.savePasswordLater() { self.press(self.wayBack) }
            return false
        }
    }
}
