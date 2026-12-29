import XCTest

final class BulkTests: AppTestCase {
    private var server: StubServer!

    private func chooseTwo(severalInventories: Bool = false) throws {
        server = try startServer()
        if severalInventories {
            launch(on: server.address, with: StubInventario.passwordWithTwoInventories)
            press(button("inventory-Home"))
        } else {
            launch(on: server.address)
        }
        reach(item("Armchair"))
        item("Armchair").press(forDuration: 1)
        press(app.buttons["Select several"].firstMatch)
        seeCount("1 selected")
        press(item("Bicycle"))
        seeCount("2 selected")
    }

    private func seeCount(_ text: String) {
        let count = app.staticTexts["selected-count"].firstMatch
        wait("The count is not \(text)") { count.exists && count.label == text }
    }

    func testTwoItemsMoveTogether() throws {
        try chooseTwo()
        XCTAssertFalse(button("scan").exists)
        keepPicture("B01-items-selected")
        press(button("move-area"))
        see(button("bulk-area-office"))
        keepPicture("B02-area")
        press(button("bulk-area-office"))
        see(app.staticTexts["2 items changed"].firstMatch)
        wait("Both items should now be in the office") {
            self.item("Bicycle").label.contains("Office") && self.item("Armchair").label.contains("Office")
        }
        XCTAssertFalse(button("end-selection").exists)
    }

    func testOnlyTheLentItemStaysBehind() throws {
        try chooseTwo(severalInventories: true)
        press(button("bulk-more"))
        let entry = button("bulk-inventory")
        see(entry)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "The keyboard covers the selection menu")
        XCTAssertEqual(entry.label, "Move to another inventory")
        press(entry)
        press(button("destination-Office"))
        see(button("bulk-area-none"))
        let move = button("confirm-move")
        reach(move)
        keepPicture("B03-inventory")
        move.tap()
        let refusal = app.descendants(matching: .any)["refusal"].firstMatch
        see(refusal)
        XCTAssertTrue(refusal.label.contains("Bicycle"), refusal.label)
        XCTAssertTrue(refusal.label.contains("It is lent out"), refusal.label)
        keepPicture("B04-refusals")
        press(button("close"))
        wait("The successful change did not reach the list") {
            !self.item("Armchair").exists && self.item("Bicycle").exists && !self.button("end-selection").exists
        }
    }

    func testTheSelectionSurvivesARestart() throws {
        try chooseTwo()
        XCUIDevice.shared.press(.home)
        wait("The app stays on the screen") { self.app.state != .runningForeground }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 2))
        app.terminate()
        app.launchForTest()
        seeCount("2 selected")
        reach(item("Armchair"))
        press(item("Armchair"))
        seeCount("1 selected")
        press(item("Bicycle"))
        seeCount("0 selected")
        press(button("select-all"))
        seeCount("30 selected")
        press(button("end-selection"))
        reach(search)
    }
}
