import XCTest

/// The places of an inventory from the first one on, and the files of a place.
final class PlaceTests: AppTestCase {
    /// With one location the tab has only the areas. The second one brings the level of the locations back.
    func testTheFirstPlacesOfAnInventory() throws {
        let server = try startServer()
        launch(on: server.address, with: StubInventario.passwordWithTwoInventories)
        press(button("inventory-Office"))
        press(tab("Places"))

        press(button("add-first-location"))
        type("House", into: field("place-name"))
        press(button("main-action"))
        press(button("add-first-area"))
        type("Kitchen", into: field("place-name"))
        press(button("icon-🍳"))
        press(button("main-action"))
        let kitchen = area("Kitchen")
        see(kitchen)
        XCTAssertLessThan(kitchen.frame.width, 300, "The area is no tile")

        press(button("add-place"))
        see(app.buttons["Area in “House”"].firstMatch)
        press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'New location'")).firstMatch)
        type("Cabin", into: field("place-name"))
        press(button("main-action"))
        let locations = app.descendants(matching: .any).matching(identifier: "location")
        wait("The locations are missing") { locations.count == 2 && !self.field("place-name").exists }
        // An iPad keeps its tiles.
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertGreaterThan(kitchen.frame.width, 300, "The area is no row")
        }

        press(kitchen)
        press(button("place-actions"))
        press(app.buttons["Edit area"].firstMatch)
        see(field("place-name"))
        let delete = button("delete-place")
        for _ in 0..<4 where !delete.exists || !delete.isHittable { app.swipeUp() }
        press(delete)
        let effect = NSPredicate(format: "label CONTAINS 'Kitchen' AND label CONTAINS 'Items will stay'")
        see(app.staticTexts.matching(effect).firstMatch)
        press(button("confirm-delete-place"))

        wait("The page of the area stays") { self.button("add-place").exists && !kitchen.exists }
        XCTAssertTrue(server.targets.contains("DELETE /api/v1/g/office/areas/areas-2?strategy=unlink"))
    }

    func testAPhotoOfAPlace() throws {
        let world = StubInventario.World()
        let files = world.files
        let server = try finish { try await StubInventario.start(in: world) }
        launch(on: server.address, ["-inventario-sample-photo"])
        checkPlaces(canWrite: true)

        press(button("add-first-files"))
        press(app.buttons["Choose a photo"].firstMatch)
        let photo = app.buttons.matching(identifier: "file").firstMatch
        see(photo)
        XCTAssertEqual(files.names(of: "kitchen"), ["Sample photo.jpeg"])
        press(photo)
        see(app.descendants(matching: .any)["viewer-title"].firstMatch)
        press(button("close-viewer"))

        reach(photo)
        photo.press(forDuration: 1)
        press(app.buttons["Remove attachment"].firstMatch)
        press(button("confirm"))
        wait("The photo stays") { !photo.exists }
        XCTAssertEqual(files.names(of: "kitchen"), [])
    }
}

extension AppTestCase {
    /// An area in the tab Places. The name comes first in its label.
    func area(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "area").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// Goes to the files of the kitchen, and looks what a person can do on the way. The steps are the same for a person
    /// who can write and for one who may only look, so a name that is wrong here fails for the first one.
    func checkPlaces(canWrite: Bool, file: StaticString = #filePath, line: UInt = #line) {
        press(tab("Places"), file: file, line: line)
        let kitchen = area("Kitchen")
        reach(kitchen, file: file, line: line)
        XCTAssertEqual(button("add-place").exists, canWrite, file: file, line: line)
        kitchen.press(forDuration: 1)
        let label = app.buttons["Print label"].firstMatch
        see(label, file: file, line: line)
        XCTAssertEqual(app.buttons["Edit"].exists, canWrite, file: file, line: line)
        leaveMenu(with: label, file: file, line: line)

        press(kitchen, file: file, line: line)
        press(app.segmentedControls.buttons["Files"].firstMatch, file: file, line: line)
        see("No photos or documents attached", file: file, line: line)
        XCTAssertEqual(button("add-files").exists, canWrite, file: file, line: line)
        XCTAssertEqual(button("add-first-files").exists, canWrite, file: file, line: line)
        press(button("place-actions"), file: file, line: line)
        see(label, file: file, line: line)
        XCTAssertEqual(app.buttons["Edit area"].exists, canWrite, file: file, line: line)
        leaveMenu(with: label, file: file, line: line)
    }

    /// The menu goes away at a tap next to it.
    private func leaveMenu(with entry: XCUIElement, file: StaticString, line: UInt) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
        wait("The menu stays", file: file, line: line) { !entry.exists }
    }
}
