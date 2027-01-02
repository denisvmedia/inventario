import XCTest

final class PlaceScenarioTests: ScenarioTestCase {
    // parity:S11
    func testS11BackLeadsFromTheItemOverThePlaceToPlaces() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch(on: server, as: Seed.owner, with: Seed.password)
        press(tab("Places"))
        let area = button("area")
        see(area)
        keepPicture("S11-places")

        press(area)
        let item = button("item")
        see(item)
        XCTAssertFalse(item.isSelected)
        let name = item.label

        press(item)
        let title = app.staticTexts["item-name"].firstMatch
        see(title)
        XCTAssertTrue(name.hasPrefix(title.label), "\(title.label) is not the item \(name)")
        back()
        wait("The items of the place are not back") { !title.exists && item.exists }
        reach(item)
        XCTAssertFalse(item.isSelected)
        // A row can appear before the navigation buttons finish fading in. Capture the
        // same list on return, when the Back button is ready and the covers have had time to load.
        reach(wayBack)
        keepPicture("S11-items")
        back()
        wait("Places is not back") { !item.exists && area.exists }
        reach(area)
    }

    private func back() { press(wayBack) }
}
