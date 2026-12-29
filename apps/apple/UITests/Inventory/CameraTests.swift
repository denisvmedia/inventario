import XCTest

/// The camera with made-up things in front of it, because a simulator has none.
final class CameraTests: AppTestCase {
    private static let camera = "-inventario-sample-camera"

    /// This server has no recognition.
    func testPhotosBecomeAnItem() throws {
        let world = StubInventario.World()
        let (forms, files) = (world.forms, world.files)
        let server = try finish { try await StubInventario.start(in: world) }
        launch(on: server.address, [Self.camera, "on"])

        press(button("scan"))
        // The buttons work next to the picture and on it.
        press(button("shutter"))
        press(button("shutter"))
        wait("There are not two photos") { self.shots.count == 2 }
        XCTAssertEqual(button("use-photos").label, "Use 2 photos")
        XCTAssertEqual(removals.element(boundBy: 0).label, "Remove photo 1")
        XCTAssertEqual(removals.element(boundBy: 1).label, "Remove photo 2")
        keepPicture("C01-photos")
        press(button("close"))
        see("Leave the camera and delete 2 photos?")
        press(app.buttons["Cancel"].firstMatch)
        press(button("remove-file"))
        wait("The photo stays") { self.shots.count == 1 && self.removals.count == 1 }
        XCTAssertEqual(removals.firstMatch.label, "Remove photo 1")
        press(button("use-photos"))

        seeRecognition("Photo recognition is not set up on this server")
        XCTAssertEqual(formFiles.count, 1)
        // Nobody else gives it a name, so the keyboard is there for it.
        type("Mug", into: field("form-name"))
        keepPicture("C02-not-set-up")
        press(button("main-action"))
        wait("The page of the item does not open") {
            self.app.staticTexts["item-name"].firstMatch.exists
                && self.app.staticTexts["item-name"].firstMatch.label == "Mug"
        }
        XCTAssertEqual(files.names(of: forms.items[0]), ["Photo.jpg"])
    }

    /// The app ends while the camera is open.
    func testNoPhotoIsLostAndEachProductGetsADraft() throws {
        let world = StubInventario.World()
        world.forms.recognizes(
            #""name": {"value": "Desk lamp"}, "brand": {"value": "Glow"}, "original_price": {"value": 39.9}"#,
            #""name": {"value": "Light bulb"}, "original_price": {"value": 4}"#
        )
        let server = try finish { try await StubInventario.start(in: world) }
        launch(on: server.address, [Self.camera, "on"])
        press(button("scan"))
        press(button("shutter"))
        press(button("shutter"))
        wait("There are not two photos") { self.shots.count == 2 }

        app.terminate()
        app.launchArguments = []
        app.launch()

        let products = app.buttons.matching(identifier: "product")
        wait("The products are not there") { products.count == 2 }
        keepPicture("C03-products")
        press(products.element(boundBy: 1))
        wait("The form has another product") { self.field("form-name").value as? String == "Light bulb" }
        XCTAssertEqual(formFiles.count, 2)
        // The photos have the same file name. Each remove action must identify its position.
        XCTAssertEqual(removals.element(boundBy: 0).label, "Remove selected file 1, Photo.jpg")
        XCTAssertEqual(removals.element(boundBy: 1).label, "Remove selected file 2, Photo.jpg")
        XCTAssertEqual(field("form-name").label, "Item name, Suggested from the photo")
        XCTAssertEqual(field("form-brand").label, "Brand")
        keepPicture("C04-suggestions")
        press(button("choose-product"))
        press(app.buttons["Add all 2 products"].firstMatch)

        wait("The inbox does not open") { self.tab("Inbox").exists && self.tab("Inbox").isSelected }
        XCTAssertEqual(world.forms.reviews.map { $0.map(\.count) }, [[2]])
    }

    /// Somebody who cannot add items finds one by its label.
    func testALabelOpensItsItem() throws {
        let server = try startServer()
        let label = "/g/library/commodities/2"
        let codes = "https://other.example\(label) \(server.address)\(label)"
        launch(on: server.address, with: StubInventario.passwordOfViewer, [Self.camera, codes])
        see(item("Bicycle"))
        XCTAssertFalse(button("scan").exists)

        press(button("scan-label"))
        let picture = app.images["live-picture"].firstMatch
        reach(picture)
        XCTAssertFalse(button("shutter").exists)
        // Each tap puts the next label in front of the camera.
        picture.tap()
        seeError("This code does not point to an item or area")
        keepPicture("C05-label")
        picture.tap()

        wait("The page of the item does not open") {
            self.app.staticTexts["item-name"].firstMatch.exists
                && self.app.staticTexts["item-name"].firstMatch.label == "Bicycle"
        }
    }

    private var removals: XCUIElementQuery { app.buttons.matching(identifier: "remove-file") }
    private var shots: XCUIElementQuery { app.images.matching(identifier: "shot") }
    private var formFiles: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "form-file") }

    private func seeRecognition(_ text: String) {
        let row = app.descendants(matching: .any)["recognition"].firstMatch
        wait("The form does not say “\(text)”") { row.exists && row.label.contains(text) }
    }
}
