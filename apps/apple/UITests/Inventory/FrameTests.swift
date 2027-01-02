import XCTest

/// The inventories, the tabs and the way out.
final class FrameTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        server = try startServer()
    }

    /// The creation works, and the list after it fails once.
    func testANewInventoryOpens() {
        launch(on: server.address)

        // The only inventory is open, so the button leads to the settings.
        press(button("account"))
        press(button("open-inventories"))
        press(button("new-inventory"))
        type("Cabin", into: field("inventory-name"))
        replaceText(of: field("inventory-currency"), with: "CZK")
        press(button("main-action"))

        press(button("retry"))
        wait("The sheet stays") { !self.button("retry").exists && !self.button("inventory-Home").exists }
        openInventories()
        see(button("inventory-Home"))
        XCTAssertTrue(button("inventory-Cabin").isSelected)
    }

    func testTheTabStaysInAnotherInventory() {
        launch(on: server.address, with: StubInventario.passwordWithTwoInventories)
        press(button("inventory-Home"))
        press(tab("Files"))

        openInventories()
        press(button("inventory-Office"))
        wait("Another tab is open") { self.tab("Files").isSelected }
        wait("The other inventory does not load") {
            self.server.targets.contains { $0.hasPrefix("GET /api/v1/g/office/locations") }
        }
        openInventories()
        press(button("inventory-Home"))
        wait("Another tab is open") { self.tab("Files").isSelected }

        // The next start leads to the same place, also when the system has ended the app.
        XCUIDevice.shared.press(.home)
        wait("The app stays on the screen") { self.app.state != .runningForeground }
        // XCTest sees the app in the background before the app knows it and saves where the person is.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        app.terminate()
        app.launchForTest()
        seeInventory()
        wait("Another tab is open") { self.tab("Files").isSelected }
    }

    /// The first look at the invitation fails.
    func testAnInvitationLeadsToItsInventory() {
        launch(on: server.address, with: StubInventario.passwordWithoutInventory)

        press(button("join-inventory"))
        type("\(server.address)/invite/\(StubInventario.invitation)", into: field("invitation"))
        press(button("retry"))
        wait("The invitation is missing") { self.app.staticTexts.containing(self.club).firstMatch.exists }
        press(button("main-action"))

        seeInventory()
        wait("The inventory does not load") {
            self.server.targets.contains { $0.hasPrefix("GET /api/v1/g/club/locations") }
        }
    }

    func testASignOutAsksFirst() {
        launch(on: server.address)
        openSettings()
        scroll(to: button("sign-out"))

        press(button("sign-out"))
        press(app.alerts.buttons["Cancel"].firstMatch)
        XCTAssertFalse(server.targets.contains("POST /api/v1/auth/logout"))
        press(button("sign-out"))
        press(button("confirm-sign-out"))

        see(field("email"))
        XCTAssertTrue(server.targets.contains("POST /api/v1/auth/logout"))
    }

    func testThePageAndTheSheetStayWhenTheDeviceTurns() {
        launch(on: server.address)
        see(item("Bicycle"))
        // On iOS 26 the tree has the list first, whatever its priority is.
        if #available(iOS 27, *) {
            if UIDevice.current.userInterfaceIdiom == .pad {
                // What every page has comes before what belongs to this one.
                checkOrder("'open-inventory'", "'account'", "'filters'", "'search'", "'item'")
            } else {
                checkOrder("'filters'", "'account'", "'search'", "'item'")
            }
        }
        openItem("Bicycle")
        // The system ignores a touch while the page still opens, and the counter needs a moment after a swipe.
        var lastSwipe = Date.distantPast
        wait("The second photo is not in sight") {
            let place = self.photos.value as? String
            if place == "1 / 5", lastSwipe.timeIntervalSinceNow < -4 {
                self.photos.swipeLeft()
                lastSwipe = Date()
            }
            return place == "2 / 5"
        }
        choose("Change status")
        press(app.descendants(matching: .any)["status-sold"].firstMatch)
        let price = field("sale-price")
        type("12", into: price)
        // The software keyboard can shrink the landscape tab enough to remove the item and its sheet.
        seeFocus(price)
        XCTAssertEqual(price.value as? String, "12")

        XCUIDevice.shared.orientation = .landscapeLeft
        wait("The app does not turn") { self.app.frame.width > self.app.frame.height }

        wait("The form has lost the price") { price.exists && price.value as? String == "12" }
        press(button("main-action"))
        wait("The form stays") { !self.field("sale-price").exists }
        XCTAssertTrue(server.targets.contains { $0.hasPrefix("PUT /api/v1/g/home/commodities/") })
        see(app.staticTexts["item-name"].firstMatch)
        XCTAssertEqual(photos.value as? String, "2 / 5")
        press(tab("Places"))
        press(tab("Items"))
        see(app.staticTexts["item-name"].firstMatch)
    }

    /// The page opens out of its cover in the list, and a pull down from the top could also close it.
    func testAPullLoadsTheItemAgainAndKeepsItsPage() {
        launch(on: server.address)
        openItem("Bicycle")
        see(photos)
        let load = "GET /api/v1/g/home/commodities/2"
        wait("The item does not load") { self.server.targets.contains(load) }

        // The place is a button, and a button takes a touch before the page does.
        for part in ["item-name", "item-area"] {
            let before = server.targets.filter { $0 == load }.count
            // The system ignores a touch while the page still opens. A page that has closed fails the next pull.
            wait("The pull from \(part) loads nothing") {
                self.pullItemPage(from: part)
                return self.server.targets.filter { $0 == load }.count > before
            }
            see(app.staticTexts["item-name"].firstMatch)
        }
        // It also scrolls up and back down to its beginning.
        app.swipeUp()
        app.swipeDown()
        press(wayBack)
        see(item("Armchair"))
    }

    private var photos: XCUIElement { app.descendants(matching: .any)["photos"].firstMatch }

    /// VoiceOver goes through the elements in the order of the tree.
    private func checkOrder(_ marks: String...) {
        let tree = app.debugDescription
        let places = marks.compactMap { tree.range(of: $0)?.lowerBound }
        XCTAssertEqual(places.count, marks.count, tree)
        XCTAssertEqual(places, places.sorted(), tree)
    }

    private let club = NSPredicate(format: "label CONTAINS 'Club'")
}
