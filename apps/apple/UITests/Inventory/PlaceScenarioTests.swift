import XCTest

final class PlaceScenarioTests: ScenarioTestCase {
    // parity:S11
    func testS11BackLeadsFromTheItemOverThePlaceToPlaces() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        connect(to: server)
        signIn(as: Seed.owner, with: Seed.password)
        press(tab("Places"))
        let area = button("area")
        see(area)
        keepPicture("S11-places")

        press(area)
        let item = button("item")
        see(item)
        XCTAssertFalse(item.isSelected)
        let name = item.label
        keepPicture("S11-items")

        press(item)
        let title = app.staticTexts["item-name"].firstMatch
        see(title)
        // A card next to the items would have a button to close it.
        XCTAssertFalse(button("close-item").exists)
        XCTAssertTrue(name.hasPrefix(title.label), "\(title.label) is not the item \(name)")
        back()
        wait("The items of the place are not back") { !title.exists && item.exists }
        reach(item)
        XCTAssertFalse(item.isSelected)
        back()
        wait("Places is not back") { !item.exists && area.exists }
        reach(area)
    }

    private func back() { press(app.navigationBars.buttons.firstMatch) }
}
