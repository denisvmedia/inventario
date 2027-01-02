import XCTest

/// The layout of a wide window, which only an iPad has.
final class WideLayoutTests: AppTestCase {
    private var server: StubServer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "An iPhone has no wide window.")
    }

    private func start(with secret: String = StubInventario.password) throws {
        server = try startServer()
        launch(on: server.address, with: secret)
        // A person with several inventories chooses one at the first start.
        if secret == StubInventario.passwordWithTwoInventories { press(button("inventory-Home")) }
        see(item("Armchair"))
    }

    /// The elements with an identifier whose upper edge is the one of the first of them.
    private func firstLine(_ id: String) -> [XCUIElement] {
        let all = app.buttons.matching(identifier: id).allElementsBoundByIndex
        let top = all.map(\.frame.minY).min() ?? 0
        return all.filter { abs($0.frame.minY - top) < 2 }
    }

    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        wait("The app does not turn") {
            (self.app.frame.width > self.app.frame.height) == orientation.isLandscape
        }
    }

    // MARK: - The top row

    /// The name of the inventory and the account button do not move from tab to tab, nor when a page opens.
    func testTheTopRowIsTheSameOnEveryPage() throws {
        try start(with: StubInventario.passwordWithTwoInventories)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            turn(orientation)
            press(tab("Items"))
            see(item("Armchair"))
            let (name, account) = (button("open-inventory"), button("account"))
            reach(account)
            let (left, right) = (name.frame, account.frame)
            func check(_ page: String) {
                wait("The inventory is at another place on \(page): \(name.frame)") { name.frame.origin == left.origin }
                wait("The account is at another place on \(page): \(account.frame)") { account.frame == right }
                XCTAssertTrue(name.isHittable && account.isHittable, page)
            }
            for title in ["Places", "Activity", "Files", "Inbox"] {
                press(tab(title))
                wait("\(title) is not open") { self.tab(title).isSelected }
                check(title)
            }
            press(tab("Places"))
            press(button("area"))
            see(button("place-actions"))
            check("the page of an area")
            press(wayBack)
            press(tab("Items"))
            openItem("Armchair")
            check("the page of an item")
            press(wayBack)
        }
    }

    func testTheNameOfTheInventoryLeadsToTheOthers() throws {
        try start(with: StubInventario.passwordWithTwoInventories)
        XCTAssertTrue(button("open-inventory").label.contains("Home"))

        press(button("open-inventory"))
        press(button("inventory-Office"))

        wait("The name is still the old one") { self.button("open-inventory").label.contains("Office") }

        // The account button leads to the settings at once, and back to the page that it was pressed on.
        press(button("account"))
        see(button("open-account"))
        press(wayBack)
        wait("The settings stay") { !self.button("open-account").exists }
    }

    /// Somebody who is about to change several items still sees where they are.
    func testTheInventoryStaysInSightDuringASelection() throws {
        try start()
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            turn(orientation)
            press(button("filters"))
            press(button("select-items"))
            press(item("Armchair"))
            see(app.staticTexts["selected-count"].firstMatch)
            XCTAssertTrue(button("open-inventory").isHittable)
            XCTAssertFalse(button("account").exists)
            press(button("end-selection"))
            reach(button("account"))
        }
    }

    // MARK: - Tiles

    func testTilesAreThreeInARowAndFourOnTheSide() throws {
        try start()
        for (orientation, count) in [(UIDeviceOrientation.portrait, 3), (.landscapeLeft, 4)] {
            turn(orientation)
            for (title, id) in [("Files", "file"), ("Items", "item")] {
                press(tab(title))
                reach(button(id))
                wait("\(title): \(firstLine(id).count) in a line") { self.firstLine(id).count == count }
            }
            let tile = firstLine("item")[0].frame
            XCTAssertEqual(tile.width, tile.height, accuracy: 1)
            XCTAssertGreaterThan(tile.width * CGFloat(count), app.frame.width * 0.85)
        }
    }

    // MARK: - The page of an item

    /// It is the same one from a list and from a place: as wide as the window, with the cross at the trailing edge.
    func testAnItemLooksTheSameFromTheListAndFromItsPlace() throws {
        try start()
        openItem("Fridge")
        let fromList = checkItemPage()
        press(button("close-item"))
        reach(item("Armchair"))

        press(tab("Places"))
        let kitchen = NSPredicate(format: "label BEGINSWITH 'Kitchen'")
        press(app.buttons.matching(identifier: "area").matching(kitchen).firstMatch)
        openItem("Fridge")
        XCTAssertEqual(checkItemPage(), fromList)
        press(button("close-item"))
        reach(item("Fridge"))
        see(button("place-actions"))
    }

    /// Returns where its parts are.
    private func checkItemPage() -> [CGRect] {
        let parts = [button("close-item"), button("edit-item"), app.staticTexts["item-name"].firstMatch]
        for part in parts { reach(part) }
        XCTAssertGreaterThan(parts[0].frame.midX, app.frame.width * 0.9)
        XCTAssertLessThan(parts[1].frame.midX, app.frame.width * 0.3)
        XCTAssertFalse(app.buttons["BackButton"].exists)
        return parts.map(\.frame.integral)
    }

    // MARK: - Groups

    func testTheItemsAreInGroupsByTheirPlaces() throws {
        startsInGroups = true
        try start()
        see(button("group-area"))
        press(button("filters"))
        press(app.switches["group-by-place"].switches.firstMatch)
        press(button("apply"))
        wait("The groups stay") { !self.button("group-area").exists }

        press(button("filters"))
        press(app.switches["group-by-place"].switches.firstMatch)
        press(button("apply"))
        press(button("group-area"))
        see(button("place-actions"))
    }
}
