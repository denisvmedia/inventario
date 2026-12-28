import XCTest

final class InventoryScenarioTests: ScenarioTestCase {
    // parity:S01
    func testS01AboutOpensBeforeAServerIsChosen() {
        launch()

        readAbout()
        keepPicture("S01-notices")
    }

    // parity:S02
    func testS02ThePasswordSignsIn() {
        launch()
        see(field("address"))
        keepPicture("S02-server")

        connect(to: server)
        keepPicture("S02-sign-in")
        signIn(as: Seed.owner, with: Seed.password)

        seeInventory()
        keepPicture("S02-signed-in")
    }

    // parity:S07
    func testS07TheSearchAndTheTilesSurviveARestart() {
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)

        see(item("Bicycle"))
        keepPicture("S07-list")
        type("Bicycle\n", into: search)
        wait("The search finds something else") { self.item("Bicycle").exists && !self.item("Camera Lens").exists }
        wait("The buttons do not come back") { !self.button("end-search").exists }
        press(button("filters"))
        press(app.buttons["Tiles"].firstMatch)
        press(button("apply"))
        wait("The items are not tiles") { self.isTile(self.item("Bicycle")) }
        keepPicture("S07-tiles")

        // The app keeps where it is when it leaves the screen.
        XCUIDevice.shared.press(.home)
        wait("The app stays on the screen") { self.app.state != .runningForeground }
        // XCTest sees the app in the background before the app knows it and saves where the person is.
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        app.terminate()
        app.launchArguments = []
        app.launch()

        wait("The tiles are gone") { self.item("Bicycle").exists && self.isTile(self.item("Bicycle")) }
        XCTAssertEqual(search.value as? String, "Bicycle")
        XCTAssertFalse(item("Camera Lens").exists)
        keepPicture("S07-restarted")

        press(button("filters"))
        press(app.buttons["List"].firstMatch)
        press(button("apply"))
        wait("The items are still tiles") { !self.isTile(self.item("Bicycle")) }
    }

    /// A row is as wide as the list, and a card is wider than high, too.
    private func isTile(_ item: XCUIElement) -> Bool { item.frame.height > item.frame.width }

    // parity:S09
    func testS09SwitchingInventoriesKeepsTheTab() throws {
        let names = try finish { [server] in try await WebStep.s09(server) }
        XCTAssertNotEqual(names.own, names.other)
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        see(item("Bicycle"))
        savePasswordLater()
        press(tab("Files"))
        press(button("account"))
        for (index, name) in [names.other, names.own].enumerated() {
            let row = button("inventory-\(name)")
            see(row)
            XCTAssertFalse(row.isSelected)
            press(row)
            wait("The inventory chooser stays open") { !row.exists }
            wait("Another tab is open") { self.tab("Files").isSelected }
            press(button("account"))
            wait("The chosen inventory is not selected") { row.exists && row.isSelected }
            keepPicture("S09-selection-\(index + 1)")
        }
    }

    // parity:S10
    func testS10SettingsLeadToAboutAndOut() {
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        seeInventory()
        openSettings()
        keepPicture("S10-settings")

        scroll(to: button("about"))
        readAbout()
        goBack()
        goBack()
        scroll(to: button("sign-out"))
        press(button("sign-out"))
        keepPicture("S10-question")
        press(button("confirm-sign-out"))

        see(field("email"))
        keepPicture("S10-signed-out")
    }
}
