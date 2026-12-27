import XCTest

final class ItemScenarioTests: ScenarioTestCase {
    // parity:S05
    func testS05AChangeOnTheWebShowsAfterARefresh() throws {
        // The first time says only which item it is.
        let item = try finish { [server] in try await WebStep.shownItem(on: server) }
        open(item, as: Seed.owner)
        see(photos)
        // What the page still loads would show the change without a refresh.
        see(facts)

        let changed = try finish { [server] in try await WebStep.s05(server) }
        // The page and the pictures of the test can take a while, and the title shows only after the refresh.
        pullItemPage()

        wait("The new area is missing") { self.area.exists && self.area.label.contains(changed.area) }
        seePhoto(changed.photo)
        keepPicture("S05-refreshed")
        checkActions(canWrite: true)
    }

    // parity:S06
    func testS06AViewerFindsNothingThatChangesAnItem() throws {
        let (changed, inventory) = try finish { [server] in
            (try await WebStep.s05(server), try await WebStep.s06(server))
        }
        open(changed.item, as: Seed.teammate, in: inventory)

        see(area)
        see(photos)
        seePhoto(changed.photo)
        checkActions(canWrite: false)
        keepPicture("S06-viewer")
    }

    // parity:S12
    func testS12TheListStaysBesideTheItem() {
        XCUIDevice.shared.orientation = .landscapeLeft
        open("Bicycle", as: Seed.owner)
        seeTheItem()
        keepPicture("S12-landscape")

        XCUIDevice.shared.orientation = .portrait
        wait("The device does not turn") { self.app.frame.height > self.app.frame.width }
        seeTheItem()
        keepPicture("S12-portrait")
    }

    /// The server clears what is missing in the record that the app sends.
    func testAnotherStatusKeepsEveryOtherField() throws {
        let before = try finish { [server] in try await WebStep.fill("Skis", on: server) }
        open("Skis", as: Seed.owner)
        choose("Change status")
        press(app.descendants(matching: .any)["status-sold"].firstMatch)
        type("1 200,50", into: field("sale-price"))
        press(button("main-action"))
        wait("The form stays") { !self.field("sale-price").exists }
        wait("The old status is still there") {
            self.app.descendants(matching: .any)["item-status"].firstMatch.label.contains("Sold")
        }

        let after = try finish { [server] in try await WebStep.record("Skis", on: server) }

        let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        XCTAssertEqual(changed, ["status", "status_date", "sale_price", "revision"])
        XCTAssertEqual(after["sale_price"], #"["1200.5"]"#)
    }

    /// An iPad has the list and the item next to each other. On an iPhone the item stays on the screen, too.
    private func seeTheItem() {
        wait("The item is gone") { self.app.staticTexts["item-name"].firstMatch.label == "Bicycle" }
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        wait("The list is not beside the item") {
            let row = self.item("Bicycle"), name = self.app.staticTexts["item-name"].firstMatch
            return row.isHittable && name.isHittable && row.frame.maxX <= name.frame.minX
        }
    }

    // MARK: - Steps

    /// The same steps for a person who can write and for one who may only look, so a name that is wrong here fails for
    /// the first one.
    private func checkActions(canWrite: Bool) {
        // It is the last part of the page, so everything above it is there.
        for _ in 0..<6 where !button("history").exists { page.swipeUp() }
        see(button("history"))
        XCTAssertEqual(button("link-document").exists, canWrite)
        XCTAssertEqual(button("add-files").exists, canWrite)
        XCTAssertEqual(button("add-photo").exists, canWrite)
        XCTAssertEqual(button("edit-item").exists, canWrite)
        press(button("item-actions"))
        see(app.buttons["Share link"].firstMatch)
        for entry in ["Change status", "Move to Trash"] {
            XCTAssertEqual(app.buttons[entry].exists, canWrite, entry)
        }
    }

    private var area: XCUIElement { app.descendants(matching: .any)["item-area"].firstMatch }

    /// Any row of the details. They come with the record of the item.
    private var facts: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'fact-'")).firstMatch
    }

    private var photos: XCUIElement { app.descendants(matching: .any)["photos"].firstMatch }

    private var page: XCUIElement { app.scrollViews.containing(.any, identifier: "item-name").firstMatch }

    /// The tile of a photo has its title. The tiles are further down on the page.
    private func seePhoto(_ title: String) {
        let tile = app.descendants(matching: .any).matching(identifier: "photo-tile")
            .matching(NSPredicate(format: "label == %@", title)).firstMatch
        for _ in 0..<6 where !tile.exists { page.swipeUp() }
        see(tile)
    }

    private func open(_ name: String, as email: String, in inventory: String? = nil) {
        launch()
        connect(to: server)
        signIn(as: email, with: Seed.password)
        if let inventory {
            // The app asks only an account that is in several inventories.
            let choice = button("inventory-\(inventory)")
            wait("No inventory opens") { choice.exists || self.search.exists }
            if choice.exists { press(choice) }
        }
        type("\(name)\n", into: search)
        openItem(name)
        see(app.staticTexts["item-name"].firstMatch)
    }
}
